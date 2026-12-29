import LifeBoardDomain
import SwiftUI

/// A past day in Library or Calendar. Today has its own card
/// (`JournalTodayLens`); the entries and the menu are shared.
struct JournalDayCard: View {
    let day: JournalDayValue
    let palette: DaypartPalette
    let actions: JournalDayActions
    @State private var isEditing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(day.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.headline)
                JournalDayStar(isStarred: day.isStarred)
                Spacer(minLength: 8)
                JournalDayMenuButton(day: day, actions: actions, isEditing: $isEditing)
            }
            // The menu's actions, also on right-click and long-press: on Mac
            // and iPad a person reaches for the header itself. The header
            // rather than the whole card, because the entries below own their
            // long-presses.
            .contentShape(Rectangle())
            .contextMenu { JournalDayMenuItems(day: day, actions: actions, isEditing: $isEditing) }
            JournalDayTitle(summary: day.summary, isEditing: isEditing, save: actions.editTitle)
            JournalDayMarks(day: day)
            JournalDayEntries(
                day: day, blocks: day.blocks, palette: palette, actions: actions, isEditing: isEditing
            )
        }
        .padding(20)
        .lifeBoardPaperCard()
        .lifeBoardMotion(.contentInsertion, value: isEditing)
    }

    /// "Day closed · Energy 4 of 5"; the energy part only when it was given.
    static func dayCloseLine(for block: JournalBlockValue) -> String {
        guard let energy = block.energy else { return String(localized: "Day closed") }
        return String(localized: "Day closed · Energy \(energy) of 5")
    }
}

/// One optional line that names the day. Read as text; a field while the day
/// is being edited, saved on Return or when focus leaves.
struct JournalDayTitle: View {
    let summary: String?
    let isEditing: Bool
    let save: (String) async -> Bool
    @State private var draft = ""
    /// The last title sent, so leaving the field and closing it save once.
    @State private var sent: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        if isEditing {
            TextField("Title", text: $draft, prompt: Text("Title").foregroundColor(Color(SemanticColorTokens.inkSecondary)))
                .font(.headline)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .submitLabel(.done)
                .frame(minHeight: 44)
                // Return resigns focus; the focus change is the one commit.
                .onSubmit { isFocused = false }
                .onChange(of: isFocused) { _, focused in if focused == false { commit() } }
                .onAppear {
                    draft = summary ?? ""
                    sent = nil
                }
                .onDisappear { commit() }
                .onChange(of: summary) { _, summary in
                    sent = nil
                    if isFocused == false { draft = summary ?? "" }
                }
                .accessibilityLabel("Day title")
                .accessibilityIdentifier("journal.day.title")
        } else if let summary, summary.isEmpty == false {
            Text(summary).font(.headline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func commit() {
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title != (summary ?? ""), title != sent else { return }
        sent = title
        Task {
            // A title that did not save can be sent again.
            if await save(title) == false { sent = nil }
        }
    }
}
