import Foundation
import Observation

/// The search screen’s state: what was typed, where to look, what was found.
@MainActor
@Observable
final class SearchModel {
    private(set) var text = ""
    private(set) var scope = SearchScope.all
    /// Nil until something has been searched for. Earlier results stay up while
    /// the next search runs, so typing does not flash the list.
    private(set) var results: SearchResults?
    /// True once a search has run for over 300 ms.
    private(set) var showsProgress = false
    private(set) var recents: [String]
    private(set) var couldNotUnlock = false

    @ObservationIgnored private let service: SearchService?
    @ObservationIgnored private let store: SearchRecentsStore
    @ObservationIgnored private let typingPause: Duration
    @ObservationIgnored private let isJournalLocked: @MainActor () -> Bool
    @ObservationIgnored private let unlock: @MainActor () async -> Bool
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var completed: UUID?
    @ObservationIgnored private var submitted: UUID?
    @ObservationIgnored private(set) var running: Task<Void, Never>?

    init(
        service: SearchService?,
        store: SearchRecentsStore = SearchRecentsStore(),
        typingPause: Duration = .milliseconds(180),
        isJournalLocked: @escaping @MainActor () -> Bool,
        unlock: @escaping @MainActor () async -> Bool
    ) {
        self.service = service
        self.store = store
        self.typingPause = typingPause
        self.isJournalLocked = isJournalLocked
        self.unlock = unlock
        recents = store.load()
    }

    func update(text typed: String) {
        guard typed != text else { return }
        text = typed
        search(after: typingPause)
    }

    func choose(_ scope: SearchScope) {
        guard scope != self.scope else { return }
        self.scope = scope
        search(after: .zero)
    }

    func repeatRecent(_ recent: String) {
        text = recent
        search(after: .zero)
    }

    /// Reads again: after an error, or on return from a record that changed.
    func refresh() {
        search(after: .zero)
    }

    // MARK: Recent searches

    /// Return on the keyboard. A search that found journal text is not kept:
    /// its words would still show after the journal locks.
    func submit() {
        let searchesJournal = scope.includes(.journal) && service?.sources.contains { $0.kind == .journal } == true
        if !searchesJournal {
            remember()
        } else if completed == generation {
            rememberIfPublic()
        } else {
            submitted = generation
        }
    }

    @discardableResult
    func didOpen(_ hit: SearchHit) -> Bool {
        guard results?.hits.contains(hit) == true else { return false }
        if hit.kind == .journal { return !isJournalLocked() && completed == generation }
        if completed == generation { rememberIfPublic() }
        return true
    }

    private func rememberIfPublic() {
        guard let results, !results.hasJournal, !results.isIncomplete, !results.showsLockedJournal else { return }
        remember()
    }

    func clearRecents() {
        submitted = nil
        recents = []
        store.clear()
    }

    private func remember() {
        guard let query = SearchQuery(text) else { return }
        recents = SearchRecents.adding(query.text, to: recents)
        store.save(recents)
    }

    // MARK: Journal

    func unlockJournal() async {
        couldNotUnlock = await unlock() == false
        if couldNotUnlock == false { refresh() }
    }

    /// The journal locked or unlocked. Its rows go at once, not after the
    /// next search ends.
    func journalAccessChanged() {
        if isJournalLocked() { results?.removeJournal() }
        refresh()
    }

    // MARK: Searching

    private func search(after pause: Duration) {
        running?.cancel()
        let token = UUID()
        generation = token
        submitted = nil
        showsProgress = false
        guard let query = SearchQuery(text) else {
            results = nil
            showsProgress = false
            return
        }
        running = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard Task.isCancelled == false else { return }
            await self?.run(query, token: token)
        }
    }

    private func run(_ query: SearchQuery, token: UUID) async {
        let slow = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, self?.generation == token else { return }
            self?.showsProgress = true
        }
        defer { slow.cancel() }
        var found = SearchResults(isIncomplete: true)
        if let service {
            found = await service.results(for: query, in: scope, isJournalLocked: isJournalLocked)
        }
        guard !Task.isCancelled, generation == token else { return }
        showsProgress = false
        completed = token
        results = found
        if submitted == token { rememberIfPublic() }
        submitted = nil
    }
}
