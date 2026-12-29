import XCTest
@testable import LifeBoard

@MainActor
final class HomeSuggestionRefreshTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testCandidatesAreRecomputedOnceTheJournalHasLoaded() async throws {
        let store = try makeStore()
        let journal = LateJournalSource()
        let registry = HomeContextCandidateProviderRegistry(providers: [journal])

        let early = await registry.candidates(context: .init(date: start, refreshBoundary: .appForeground))
        store.refreshContext(candidates: early, permitsSensitiveHomeContent: true, now: start)
        XCTAssertTrue(store.contextSelection.candidates.isEmpty)

        await journal.finishLoading()
        let later = start.addingTimeInterval(3)
        let loaded = await registry.candidates(context: .init(date: later, refreshBoundary: .trackerCommit))
        store.refreshContext(candidates: loaded, permitsSensitiveHomeContent: true, now: later)
        XCTAssertEqual(store.contextSelection.candidates.map(\.id), ["journal"])
    }

    func testAnEmptyListStillWaitsForAScrollToEnd() throws {
        let store = try makeStore()
        store.refreshContext(candidates: [], permitsSensitiveHomeContent: true, now: start)
        store.setContextFrozen(true, reason: "home-scroll")
        let later = start.addingTimeInterval(3)
        store.refreshContext(candidates: [suggestion("journal")], permitsSensitiveHomeContent: true, now: later)
        XCTAssertTrue(store.contextSelection.candidates.isEmpty)

        store.setContextFrozen(false, reason: "home-scroll")
        store.applyPendingContext(now: later)
        XCTAssertEqual(store.contextSelection.candidates.map(\.id), ["journal"])
    }

    func testAHeldChangeArrivesWhenTheDisplayTimeEnds() async throws {
        let store = try makeStore(minimumContextDisplay: 0.5)
        let now = Date()
        store.refreshContext(candidates: [suggestion("first")], permitsSensitiveHomeContent: true, now: now)
        store.refreshContext(candidates: [suggestion("second")], permitsSensitiveHomeContent: true, now: now)
        XCTAssertEqual(store.contextSelection.candidates.map(\.id), ["first"])

        for _ in 0..<60 where store.contextSelection.candidates.map(\.id) != ["second"] {
            try await _Concurrency.Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(store.contextSelection.candidates.map(\.id), ["second"])
    }

    func testASupersededImmediateRefreshStaysImmediate() async {
        let coordinator = AdaptiveHomeRefreshCoordinator(debounce: {})
        let recorder = UrgencyRecorder(coordinator: coordinator)
        coordinator.request(now: start, boundary: .appForeground, immediate: true, deferred: false,
                            operation: recorder.run)
        await coordinator.waitUntilSettled()
        XCTAssertEqual(recorder.urgencies, [.immediate, .immediate])
    }

    private func makeStore(minimumContextDisplay: TimeInterval = 45) throws -> AdaptiveHomeStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "HomeSuggestionRefreshTests.\(UUID().uuidString)"))
        return AdaptiveHomeStore(
            repository: nil,
            contextPreferences: HomeContextPreferenceStore(defaults: defaults),
            minimumContextDisplay: minimumContextDisplay
        )
    }

    private func suggestion(_ id: String) -> HomeContextCandidate {
        HomeContextCandidate(
            id: id, widgetKind: .journal, title: id, reason: .init(message: id, signal: id),
            destination: .journal, priority: 180, relevantFrom: .distantPast
        )
    }
}

private actor LateJournalSource: HomeContextCandidateSource {
    nonisolated let providerID = "journal"
    private var hasLoaded = false

    func finishLoading() { hasLoaded = true }

    func candidates(context: HomeContextCandidateContext) async -> [HomeContextCandidate] {
        guard hasLoaded else { return [] }
        return [HomeContextCandidate(
            id: "journal", widgetKind: .journal, title: "Write about today",
            reason: .init(message: "No entry today", signal: "time of day"),
            destination: .journal, priority: 180, relevantFrom: context.date
        )]
    }
}

/// Asks for an automatic refresh while the first, immediate one is running.
@MainActor
private final class UrgencyRecorder {
    private(set) var urgencies: [HomeRefreshUrgency] = []
    private let coordinator: AdaptiveHomeRefreshCoordinator

    init(coordinator: AdaptiveHomeRefreshCoordinator) { self.coordinator = coordinator }

    func run(_ request: HomeRefreshRequest, generation: Int) async {
        urgencies.append(request.urgency)
        guard urgencies.count == 1 else { return }
        coordinator.request(now: request.now, boundary: .taskMutation, immediate: false, deferred: false,
                            operation: run)
    }
}
