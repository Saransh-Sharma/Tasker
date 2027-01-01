import Foundation

/// Keeps the page's draft behind the typing and out of the way of a save.
///
/// Drafts are written after a short pause, one at a time. A save takes the
/// words it is given, drops the waiting draft, and lets one already on its way
/// land first, so no late draft can bring old words back after the entry.
@MainActor
final class JournalPageWriter {
    /// Time for the keyboard to hand over a word it was still composing.
    static let inputSettle: Duration = .milliseconds(60)
    private static let pause: Duration = .milliseconds(250)

    private var waiting: Task<Void, Never>?
    private var writing: Task<Void, Never>?
    private var writesInFlight = 0
    private var isSaving = false
    /// The last draft sent, so its echo is not taken for a new one.
    private var lastSent: String?
    private var editPosition: Int?
    private var startedOn: Date?

    /// Freeze the page when editing begins, before the debounce or an import.
    private func pageDate(in store: JournalStore) -> Date {
        if let startedOn { return startedOn }
        let date = store.draft?.day ?? Date()
        startedOn = date
        return date
    }

    func movedCursor(to offset: Int, text: String, promptID: String?, store: JournalStore) {
        guard !isSaving, !text.isEmpty, offset != editPosition else { return }
        editPosition = offset
        schedule(text, promptID: promptID, to: store)
    }


    func schedule(_ text: String, promptID: String?, to store: JournalStore) {
        waiting?.cancel()
        guard isSaving == false else { return }
        if !text.isEmpty { _ = pageDate(in: store) }
        waiting = Task {
            try? await Task.sleep(for: Self.pause)
            guard Task.isCancelled == false else { return }
            flush(text, promptID: promptID, to: store)
        }
    }

    func flush(_ text: String, promptID: String?, to store: JournalStore) {
        waiting?.cancel()
        waiting = nil
        guard !isSaving else { return }
        let position = editPosition ?? store.draft?.editPosition
        guard writesInFlight > 0 || text != (store.draft?.text ?? "") ||
                (!text.isEmpty && position != store.draft?.editPosition) else { return }
        let date = pageDate(in: store)
        if text.isEmpty {
            startedOn = nil
            editPosition = nil
        }
        lastSent = text
        writesInFlight += 1
        let previous = writing
        writing = Task {
            await previous?.value
            await store.saveDraftText(text, promptID: promptID, editPosition: position, for: date)
            writesInFlight -= 1
        }
    }

    func save(
        _ text: String, promptID: String?, to store: JournalStore, receipts: DurableReceiptStore
    ) async -> Bool {
        guard isSaving == false else { return false }
        isSaving = true
        waiting?.cancel()
        waiting = nil
        let date = pageDate(in: store)
        await writing?.value
        let saved = await store.saveEntry(
            text, promptID: promptID, on: date, receipts: receipts, fromTodayPage: true
        )
        if saved {
            startedOn = nil
            editPosition = nil
        }
        isSaving = false
        lastSent = nil
        // The words are still on the page, so keep them safe there.
        if saved == false { flush(text, promptID: promptID, to: store) }
        return saved
    }

    /// Whether a stored draft came from somewhere else: the first load, the
    /// composer, or an Undo handing words back.
    func takes(_ incoming: String) -> Bool {
        guard isSaving == false, writesInFlight == 0, incoming != lastSent else { return false }
        lastSent = nil
        startedOn = nil
        editPosition = nil
        return true
    }
}
