import LifeBoardDomain
import SwiftUI

/// The date line's mood: its name once logged, "Mood" until then.
struct JournalMoodButton: View {
    let mood: JournalMood?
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
                Text(mood?.displayName ?? String(localized: "Mood"))
            }
            .lifeboardFont(.bodyStrong)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mood")
        .accessibilityValue(mood?.displayName ?? String(localized: "Not logged"))
        .accessibilityHint(isOpen ? String(localized: "Closes the moods") : String(localized: "Opens the moods"))
        .accessibilityIdentifier("journal.today.mood")
    }
}

/// Every mood, none preselected. One tap saves.
struct JournalMoodFaces: View {
    let isSaving: Bool
    let onPick: (JournalMood) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 120 : 60), spacing: 4)],
            spacing: 8
        ) {
            ForEach(JournalMood.dialOrder) { mood in
                Button { onPick(mood) } label: {
                    VStack(spacing: 4) {
                        Image(mood.faceAssetName).resizable().scaledToFit().frame(width: 40, height: 40)
                            .accessibilityHidden(true)
                        Text(mood.displayName)
                            .lifeboardFont(.meta)
                            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mood.displayName)
                .accessibilityIdentifier("journal.today.mood.\(mood.rawValue)")
            }
        }
        .disabled(isSaving)
        .accessibilityElement(children: .contain)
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
