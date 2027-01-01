import LifeBoardDomain
import SwiftUI

/// The date line's mood: its name once logged, "Mood" until then.
struct JournalMoodButton: View {
    let mood: JournalMood?
    var word: String? = nil
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let mood {
                    Image(mood.faceAssetName).resizable().scaledToFit().frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "face.smiling").accessibilityHidden(true)
                }
                Text(word ?? mood?.displayName ?? String(localized: "Mood"))
            }
            .lifeboardFont(.bodyStrong)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mood")
        .accessibilityValue(word ?? mood?.displayName ?? String(localized: "Not logged"))
        .accessibilityHint(isOpen ? String(localized: "Closes the moods") : String(localized: "Opens the moods"))
        .accessibilityIdentifier("journal.today.mood")
    }
}

/// Track and Journal share the same explicit review. Older mood values remain
/// available through More feelings, including when editing an existing check-in.
struct JournalMoodFaces: View {
    let isSaving: Bool
    let onPick: (JournalMood) -> Void

    var body: some View {
        JournalFeelingPicker(isSaving: isSaving) { mood, _ in onPick(mood) }
    }
}

struct JournalFeelingPicker: View {
    let isSaving: Bool
    let onPick: (JournalMood, FolioFeeling?) -> Void
    @State private var feeling = FolioFeeling.fine
    @State private var specificMood: JournalMood?
    @State private var review = false
    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var word: String { specificMood?.displayName ?? feeling.word }

    var body: some View {
        VStack(spacing: 14) {
            Text("How was it?")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let specificMood {
                Image(specificMood.faceAssetName).resizable().scaledToFit()
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
            } else {
                FolioSidekick(size: 114, state: feeling.pose, isMood: true)
                    .accessibilityHidden(true)
            }
            Text(word)
                .font(.title2.bold())
                .accessibilityIdentifier("journal.mood.word")
            if review {
                Button("Save") { onPick(specificMood ?? feeling.mood, specificMood == nil ? feeling : nil) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .buttonBorderShape(.capsule)
                    .accessibilityIdentifier("journal.mood.save")
                Button("Change feeling") { review = false }.frame(minHeight: 44)
            } else {
                choices
                Button("Review") { review = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .buttonBorderShape(.capsule)
                    .accessibilityIdentifier("journal.mood.review")
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 12)
        .disabled(isSaving)
        .privacySensitive()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var choices: some View {
        if specificMood == nil {
            Slider(value: Binding(
                get: { Double(feeling.rawValue) },
                set: { value in if let stop = FolioFeeling(rawValue: Int(value)) { choose(stop) } }
            ), in: 0...4, step: 1)
            .accessibilityLabel("How was it?")
            .accessibilityValue(feeling.word)
            .accessibilityIdentifier("journal.mood.slider")
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 150 : 84), spacing: 6)]) {
            ForEach(FolioFeeling.allCases) { option in
                chip(option.word, selected: specificMood == nil && option == feeling) { choose(option) }
                    .accessibilityIdentifier("journal.mood.stop.\(option.rawValue)")
            }
        }
        DisclosureGroup("More feelings", isExpanded: $expanded) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 6)]) {
                ForEach(JournalMood.dialOrder) { mood in
                    chip(mood.displayName, selected: specificMood == mood) { specificMood = mood }
                        .accessibilityIdentifier("journal.today.mood.\(mood.rawValue)")
                }
            }
        }
        .font(.subheadline)
    }

    private func chip(_ name: String, selected: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            Text(name).font(.subheadline.weight(selected ? .bold : .regular))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Color.accentColor.opacity(0.15) : .clear, in: Capsule())
                .overlay { Capsule().stroke(selected ? Color.accentColor : Color.secondary.opacity(0.25)) }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func choose(_ next: FolioFeeling) {
        guard next != feeling || specificMood != nil else { return }
        specificMood = nil
        feeling = next
        Haptic.pick.play()
    }
}

/// The one optional follow-up: reasons, and an energy level.
struct JournalMoodFollowUpSheet: View {
    /// Returns whether the check-in was updated.
    let onSave: (Int?, [String]) async -> Bool

    @State private var reasons: [String] = []
    @State private var ownReasons: [String] = []
    @State private var draft = ""
    @State private var energy: Int?
    @State private var isSaving = false
    @State private var showsFailure = false
    @FocusState private var isAdding: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    OptionFlow(spacing: 8) {
                        ForEach(JournalMoodReasons.catalog) { reason in
                            chip(reason.title, symbol: reason.systemImage, isOn: reasons.contains(reason.id)) {
                                toggle(reason.id)
                            }
                            .accessibilityIdentifier("journal.mood.reason.\(reason.id)")
                        }
                        ForEach(ownReasons, id: \.self) { reason in
                            chip(reason, symbol: "tag", isOn: reasons.contains(reason)) { toggle(reason) }
                        }
                    }
                    TextField("Add your own", text: $draft)
                        .lifeboardFont(.body)
                        .focused($isAdding)
                        .submitLabel(.done)
                        .onSubmit(addOwnReason)
                        .padding(12)
                        .frame(minHeight: 44)
                        .lifeBoardClaySurface(.well, cornerRadius: Radius.field)
                        .privacySensitive()
                        .accessibilityIdentifier("journal.mood.reason.own")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Energy").lifeboardFont(.bodyStrong)
                            .accessibilityAddTraits(.isHeader)
                        HStack(spacing: 8) {
                            ForEach(1...5, id: \.self) { level in
                                chip("\(level)", symbol: nil, isOn: energy == level) {
                                    energy = energy == level ? nil : level
                                }
                                .accessibilityLabel(String(localized: "Energy \(level) of 5"))
                            }
                        }
                    }
                    if showsFailure {
                        Text("Couldn’t save check-in. Try again.")
                            .lifeboardFont(.support)
                            .foregroundStyle(Color.lifeboard(.statusDanger))
                    }
                }
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { GrainedCanvas() }
            .navigationTitle("What’s behind it?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(isSaving || (reasons.isEmpty && energy == nil && cleaned(draft).isEmpty))
                        .accessibilityIdentifier("journal.mood.followUp.save")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("journal.mood.followUp")
    }

    private func chip(_ title: String, symbol: String?, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptic.pick.play()
            action()
        } label: {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(title)
            }
            .font(.subheadline.weight(isOn ? .semibold : .regular))
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .background(
                Color(isOn ? SemanticColorTokens.foundationSurfaceSelected : SemanticColorTokens.foundationSurfaceRecessed),
                in: Capsule()
            )
            .overlay {
                if isOn { Capsule().strokeBorder(Color(SemanticColorTokens.foundationApricotInk), lineWidth: 1.5) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    private func toggle(_ id: String) {
        if let index = reasons.firstIndex(of: id) { reasons.remove(at: index) } else { reasons.append(id) }
    }

    /// Reasons are stored as one comma-separated line, so a comma ends a word.
    private func cleaned(_ text: String) -> String {
        text.components(separatedBy: CharacterSet(charactersIn: ",\n")).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func addOwnReason() {
        let reason = cleaned(draft)
        draft = ""
        guard reason.isEmpty == false else { return }
        if ownReasons.contains(reason) == false { ownReasons.append(reason) }
        if reasons.contains(reason) == false { reasons.append(reason) }
    }

    private func save() {
        guard isSaving == false else { return }
        // Words still in the field count; nobody types a reason to lose it.
        addOwnReason()
        isSaving = true
        showsFailure = false
        Task {
            if await onSave(energy, reasons) {
                dismiss()
            } else {
                Haptic.fail.play()
                showsFailure = true
            }
            isSaving = false
        }
    }
}
