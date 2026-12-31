import LifeBoardDomain
import SwiftUI

/// The day an entry is being written for.
struct JournalWriteDay: Identifiable {
    let date: Date
    var id: Date { date }
}

/// The text composer for a day other than today, on that day's own draft.
private struct JournalDayComposer: View {
    let store: JournalStore
    let date: Date
    let onSaved: () -> Void

    private static let prompt = JournalPrompt(
        id: "pastDay", title: String(localized: "What happened that day?"), supportiveCopy: ""
    )

    var body: some View {
        JournalTextComposer(
            title: date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()),
            prompt: Self.prompt,
            initialText: store.dayDrafts.text(for: date),
            onDraftChanged: { text, _ in store.dayDrafts.save(text, for: date) },
            onSave: { text in
                let saved = await store.saveEntry(text, promptID: Self.prompt.id, on: date, receipts: .shared)
                if saved { onSaved() }
                return saved
            }
        )
    }
}

/// The sheets that reach back in the journal: writing for an earlier day and
/// Recently deleted. Both close when the journal locks.
struct JournalRecallSheets: ViewModifier {
    let store: JournalStore
    let isUnlocked: Bool
    @Binding var writeDay: JournalWriteDay?
    /// The day that was just written.
    let onWrote: (JournalDayValue) -> Void

    @State private var showsTrash = false
    @Environment(\.lifeBoardRootActivity) private var rootActivity

    func body(content: Content) -> some View {
        content
            .sheet(item: $writeDay) { day in
                JournalDayComposer(store: store, date: day.date) {
                    if let written = store.allDays.first(where: { Calendar.current.isDate($0.day, inSameDayAs: day.date) }) {
                        onWrote(written)
                    }
                }
            }
            .sheet(isPresented: $showsTrash) { JournalTrashView(store: store) }
            .onChange(of: store.trash.listRequestID) { _, _ in
                if isUnlocked, rootActivity.isSelected { showsTrash = true }
            }
            .onChange(of: isUnlocked, initial: true) { _, unlocked in
                store.trash.isUnlocked = unlocked
                guard unlocked == false else { return }
                showsTrash = false
                writeDay = nil
            }
    }
}
