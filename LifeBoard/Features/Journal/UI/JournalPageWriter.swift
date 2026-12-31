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

    func schedule(_ text: String, promptID: String?, to store: JournalStore) {
        waiting?.cancel()
        guard isSaving == false else { return }
        waiting = Task {
            try? await Task.sleep(for: Self.pause)
            guard Task.isCancelled == false else { return }
            flush(text, promptID: promptID, to: store)
        }
    }

    func flush(_ text: String, promptID: String?, to store: JournalStore) {
        waiting?.cancel()
        waiting = nil
        guard isSaving == false, writesInFlight > 0 || text != (store.draft?.text ?? "") else { return }
        lastSent = text
        writesInFlight += 1
        let previous = writing
        writing = Task {
            await previous?.value
            await store.saveDraftText(text, promptID: promptID)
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
        await writing?.value
        let saved = await store.saveEntry(text, promptID: promptID, receipts: receipts)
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
        return true
    }
}
