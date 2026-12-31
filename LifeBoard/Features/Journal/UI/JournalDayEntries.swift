import LifeBoardDomain
import SwiftUI

/// A day's entries, each with its time. Shared by today's card and past days.
struct JournalDayEntries: View {
    let day: JournalDayValue
    let blocks: [JournalBlockValue]
    let palette: DaypartPalette
    let actions: JournalDayActions
    let isEditing: Bool

    @State private var editingBlock: JournalBlockValue?
    @State private var playback = JournalAudioPlaybackController()
    @State private var mediaRevealProgress = 0.0
    @State private var inspectedPhoto: JournalMediaValue?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Several sittings in one day read as separate entries: a three hour
        // gap, or a new save, starts a new group. Storage stays one record per
        // day; the grouping is derived at read time.
        let groups = JournalEntryGrouping.entries(for: blocks)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(groups) { group in
                ForEach(group.blocks) { block in
                    row(block, startsEntry: block.id == group.id)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $editingBlock) { block in
            JournalBlockTextEditor(initialText: block.text ?? "") { text in
                await actions.editText(block.id, text)
            }
        }
        .sheet(item: $inspectedPhoto) { media in
            JournalPhotoInspector(media: media)
        }
        // The reveal is for media that was just added, not for a library row
        // scrolling back into view.
        .onAppear { mediaRevealProgress = 1 }
        .onChange(of: day.blocks.count) { previous, updated in
            guard reduceMotion == false, updated > previous else { return }
            mediaRevealProgress = 0
            withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)) { mediaRevealProgress = 1 }
        }
        .onDisappear { playback.stop() }
    }

    private func row(_ block: JournalBlockValue, startsEntry: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                time(block, startsEntry: startsEntry)
                VStack(alignment: .leading, spacing: 8) { content(block) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // The prose keeps the width; each entry's menu shows while the day
            // is being edited, and is always on long-press and right-click.
            if isEditing {
                Menu { blockMenuItems(block) } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(blockActionsLabel(block))
            }
        }
        // Selectable text inside keeps its own Copy menu: the innermost wins.
        .contentShape(RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
        .contextMenu { blockMenuItems(block) }
    }

    private func time(_ block: JournalBlockValue, startsEntry: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(block.createdAt.formatted(date: .omitted, time: .shortened))
                .monospacedDigit()
            // A journal does not quietly rewrite its own history.
            if JournalBlockTextEdit.isEdited(block) {
                Text("Edited")
            }
        }
        .font(.caption)
        .foregroundStyle(palette.color(for: .foregroundSecondary))
        .lineLimit(1)
        .fixedSize()
        .padding(.top, 4)
        .frame(minWidth: 56, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(JournalBlockTextEdit.timestampLabel(for: block))
        .accessibilityIdentifier(startsEntry ? "journal.day.entry.\(block.id.uuidString)" : "journal.day.time.\(block.id.uuidString)")
    }

    @ViewBuilder
    private func content(_ block: JournalBlockValue) -> some View {
        if let mood = block.mood {
            HStack(spacing: 8) {
                Image(mood.faceAssetName).resizable().scaledToFit().frame(width: 28, height: 28)
                    .accessibilityHidden(true)
                Text("\(FolioFeeling.read(block.promptID)?.word ?? mood.displayName)\(block.energy.map { " · " + String(localized: "Energy \($0) of 5") } ?? "")")
            }
        }
        if block.kind == .dayClose {
            Text(JournalDayCard.dayCloseLine(for: block)).font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.color(for: .foregroundSecondary))
        }
        if let reasonIDs = JournalMoodReasons.decode(block.text) {
            if reasonIDs.isEmpty == false { reasons(reasonIDs) }
        } else if let text = block.text, text.isEmpty == false {
            Text(text).font(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        if block.kind == .photo { photo(block) }
        if block.kind == .audio { recording(block) }
    }

    /// Why the mood was what it was, as chips.
    private func reasons(_ ids: [String]) -> some View {
        OptionFlow(spacing: 8) {
            ForEach(ids, id: \.self) { id in
                Text(JournalMoodReasons.reason(id: id)?.title ?? id.capitalized)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(SemanticColorTokens.foundationSurfaceRecessed).opacity(0.7), in: Capsule())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reasons: " + JournalMoodReasons.titles(for: ids).joined(separator: ", "))
    }

    @ViewBuilder
    private func photo(_ block: JournalBlockValue) -> some View {
        if let media = day.media.first(where: { $0.id == block.mediaID }), let payload = media.payload {
            Button { inspectedPhoto = media } label: {
                // Decoded off the main thread at display size and cached; a
                // fixed height keeps the row from jumping when it arrives.
                JournalPhotoThumbnail(id: media.id, payload: payload, pointSide: 420)
                    .frame(maxWidth: .infinity)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
                    .lifeboardJournalMediaReveal(progress: mediaRevealProgress)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Photo")
            .accessibilityHint("Opens full screen")
        } else {
            unavailableAttachment(
                title: String(localized: "Photo unavailable"), symbol: "photo.badge.exclamationmark", blockID: block.id
            )
        }
    }

    @ViewBuilder
    private func recording(_ block: JournalBlockValue) -> some View {
        if let media = day.media.first(where: { $0.id == block.mediaID }), media.relativePath?.isEmpty == false {
            Button { playback.toggle(media) } label: {
                Label(
                    playback.playingMediaID == media.id ? "Stop recording" : "Play recording",
                    systemImage: playback.playingMediaID == media.id ? "stop.circle.fill" : "play.circle.fill"
                )
                .frame(minHeight: 44)
            }
            .buttonStyle(.borderless)
            if let duration = media.duration {
                Text(Self.duration(duration))
                    .font(.caption)
                    .foregroundStyle(palette.color(for: .foregroundSecondary))
            }
        } else {
            unavailableAttachment(
                title: String(localized: "Recording unavailable"), symbol: "waveform.badge.exclamationmark", blockID: block.id
            )
        }
    }

    private func unavailableAttachment(title: String, symbol: String, blockID: UUID) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
            Text("Restore a backup or remove it.")
                .font(.caption)
                .foregroundStyle(palette.color(for: .foregroundSecondary))
            Button("Remove attachment", role: .destructive) { actions.deleteBlock(blockID) }
                .font(.caption.weight(.semibold))
                .frame(minHeight: 44)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.color(for: .layerOne).opacity(0.22), in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func blockActionsLabel(_ block: JournalBlockValue) -> String {
        switch block.kind {
        case .photo: String(localized: "Photo actions")
        case .audio: String(localized: "Recording actions")
        case .mood: String(localized: "Check-in actions")
        case .dayClose: String(localized: "Day closed actions")
        default: String(localized: "Entry actions")
        }
    }

    /// Shared by an entry's "…" button and its long-press menu.
    @ViewBuilder
    private func blockMenuItems(_ block: JournalBlockValue) -> some View {
        if block.kind == .photo, let media = day.media.first(where: { $0.id == block.mediaID }), media.payload != nil {
            Button("View full screen", systemImage: "arrow.up.left.and.arrow.down.right") { inspectedPhoto = media }
            Button("Edit photo", systemImage: "crop.rotate") { actions.editPhoto(media) }
        }
        if JournalBlockTextEdit.isEditable(block) {
            Button("Edit text", systemImage: "pencil") { editingBlock = block }
        }
        if day.blocks.first?.id != block.id {
            Button("Move earlier", systemImage: "arrow.up") { actions.moveBlock(block.id, -1) }
        }
        if day.blocks.last?.id != block.id {
            Button("Move later", systemImage: "arrow.down") { actions.moveBlock(block.id, 1) }
        }
        // Runs at once; the host's receipt brings the entry back.
        Button("Delete entry", systemImage: "trash", role: .destructive) { actions.deleteBlock(block.id) }
    }

    private static func duration(_ interval: TimeInterval) -> String {
        String(format: "%d:%02d", Int(interval) / 60, Int(interval) % 60)
    }
}
