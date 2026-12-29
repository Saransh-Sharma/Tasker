import SwiftUI

/// One chip under "Add task".
enum ComposerChipItem: Identifiable, Equatable {
    /// A value with a picker: the day and time, reminder, duration or repeat.
    case value(CaptureValueField, InterpretationChip)
    /// A value turned off in its picker, still one tap from coming back.
    case unset(CaptureValueField)
    /// Asked for in the text and not read.
    case gap(CaptureGap)
    /// A tag, project, priority or place, or a chip that only informs.
    case word(InterpretationChip)

    var id: String {
        switch self {
        case .value(let field, _), .unset(let field): field.rawValue
        case .gap(let gap): gap.field.rawValue
        case .word(let chip): "word.\(chip.label)"
        }
    }

    var field: CaptureValueField? {
        switch self {
        case .value(let field, _), .unset(let field): field
        case .gap(let gap): gap.field
        case .word: nil
        }
    }

    static func items(for interpretation: ComposerInterpretation, edits: CaptureEdits) -> [ComposerChipItem] {
        guard let parsed = interpretation.taskCapture, let text = interpretation.taskText else {
            return interpretation.chips.map(ComposerChipItem.word)
        }
        var items = interpretation.chips.map { chip in
            chip.valueField.map { ComposerChipItem.value($0, chip) } ?? .word(chip)
        }
        if edits.overrides.turnsReminderOff { items.append(.unset(.reminder)) }
        return items + CaptureGap.gaps(in: text, parsed: parsed, edits: edits).map(ComposerChipItem.gap)
    }
}

extension ComposerInterpretation {
    private var taskDraft: LifeThreadCaptureDraft? {
        guard case .captureDraft(let draft) = resolution, draft.kind == .task else { return nil }
        return draft
    }

    var taskCapture: ParsedCapture? { taskDraft?.seed?.parsedCapture }
    var taskText: String? { taskDraft?.text }
}

/// Every chip, on as many lines as it takes, and the open chip’s picker below.
/// At accessibility sizes one label can fill the row, so each chip gets its own
/// line and may wrap.
///
/// Changing one chip can change another. That chip shows the attention state
/// for a moment and VoiceOver reads its new value.
struct ComposerInterpretationChips: View {
    let interpretation: ComposerInterpretation
    let edits: CaptureEdits
    let onClear: (ComposerChipItem) -> Void
    let onPick: (CaptureValueChange) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The words behind each changed chip; a chip’s `id` is new every time.
    @State private var changedWords: Set<[String]> = []
    @State private var openField: CaptureValueField?
    /// The chip the person just set. Its new value is not news to them.
    @State private var editedField: CaptureValueField?

    var body: some View {
        let items = ComposerChipItem.items(for: interpretation, edits: edits)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(OptionFlow(spacing: 8))
        VStack(alignment: .leading, spacing: 8) {
            layout {
                ForEach(items) { chip(for: $0) }
            }
            if let openField, let parsed = interpretation.taskCapture, items.contains(where: { $0.field == openField }) {
                ComposerValuePicker(field: openField, parsed: parsed) { change, isFinished in
                    editedField = openField
                    if isFinished { self.openField = nil }
                    onPick(change)
                }
                .id(openField)
                .transition(.opacity)
            }
        }
        .lifeBoardMotion(.localState, value: changedWords)
        .lifeBoardMotion(.cardReflow, value: openField)
        .onChange(of: interpretation.chips) { old, new in announceChanges(from: old, to: new) }
        .task(id: changedWords) {
            guard changedWords.isEmpty == false else { return }
            try? await Task.sleep(for: .seconds(3))
            guard Task.isCancelled == false else { return }
            changedWords = []
        }
    }

    @ViewBuilder
    private func chip(for item: ComposerChipItem) -> some View {
        switch item {
        case .value(let field, let chip):
            ValueChip(
                label: field.name,
                state: changedWords.contains(chip.sourceTexts) ? .attention(chip.label) : .filled(chip.label),
                systemImage: chip.systemImage,
                onEdit: { toggle(field) },
                onClear: { clear(item) }
            )
            .accessibilityIdentifier("lifeThread.interpretation.chip.\(field.rawValue)")
        case .unset(let field):
            ValueChip(label: field.name, state: .empty, onEdit: { toggle(field) })
                .accessibilityIdentifier("lifeThread.interpretation.chip.\(field.rawValue)")
        case .gap(let gap):
            ValueChip(
                label: gap.field.name,
                state: .attention(gap.label),
                onEdit: { toggle(gap.field) },
                onClear: { clear(item) }
            )
            .accessibilityIdentifier("lifeThread.interpretation.gap.\(gap.field.rawValue)")
        case .word(let chip):
            ComposerWordChip(chip: chip) {
                Haptic.pick.play()
                clear(item)
            }
        }
    }

    private func toggle(_ field: CaptureValueField) {
        openField = openField == field ? nil : field
    }

    private func clear(_ item: ComposerChipItem) {
        editedField = nil
        openField = nil
        onClear(item)
    }

    private func announceChanges(from old: [InterpretationChip], to new: [InterpretationChip]) {
        let changed = InterpretationChip.changed(from: old, to: new)
            .filter { $0.valueField == nil || $0.valueField != editedField }
        guard changed.isEmpty == false else { return }
        changedWords = Set(changed.map(\.sourceTexts))
        // High priority: focus moves off the removed chip at the same time.
        var spoken = AttributedString(changed.map(\.spokenValue).joined(separator: ", "))
        spoken.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(spoken).post()
    }
}

/// A value without a picker: its words can only be read or not.
private struct ComposerWordChip: View {
    let chip: InterpretationChip
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                if let systemImage = chip.systemImage {
                    Image(systemName: systemImage)
                        .foregroundStyle(Color.lifeboard(.accentPrimary))
                        .accessibilityHidden(true)
                }
                Text(chip.label)
            }
            .padding(.leading, 16)
            .padding(.trailing, chip.isRemovable ? 4 : 16)
            if chip.isRemovable {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .lifeboardFont(.caption2)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(chip.label)")
                .accessibilityHint("Keeps the words")
            }
        }
        .lifeboardFont(.buttonSmall)
        .foregroundStyle(Color.lifeboard(.textPrimary))
        .frame(minHeight: 44)
        .lifeBoardClaySurface(.resting, cornerRadius: Radius.pill)
        .accessibilityElement(children: .combine)
    }
}

extension CaptureValueField {
    var name: String {
        switch self {
        case .when: String(localized: "Date")
        case .reminder: String(localized: "Reminder")
        case .duration: String(localized: "Duration")
        case .repeatPattern: String(localized: "Repeat")
        }
    }
}

extension CaptureGap {
    var label: String {
        switch self {
        case .repeatPattern: String(localized: "Repeat not set")
        case .reminder: String(localized: "Reminder not set")
        }
    }
}
