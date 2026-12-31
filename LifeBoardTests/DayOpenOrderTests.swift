import XCTest
@testable import LifeBoard

@MainActor
final class DayOpenOrderTests: XCTestCase {
    private let day = DayCloseTestSupport.day
    private let calendar = DayCloseTestSupport.calendar

    private func makeStore(
        _ tasks: [PlanningTaskSummary],
        coordinator: KeepingScenarioCoordinator = KeepingScenarioCoordinator()
    ) throws -> DayCloseStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "DayOpenOrderTests.\(UUID().uuidString)"))
        return DayCloseStore(
            reader: RecordedDayCloseReader(tasks: tasks),
            scenarios: coordinator,
            day: day,
            retrospectiveDay: DayCloseTestSupport.yesterday,
            calendar: calendar,
            closureLog: DayLoopClosureLog(defaults: defaults),
            proposalSignalStore: SilentProposalSignalStore(),
            automaticStarts: DayOpenAutoStartLog(defaults: defaults)
        )
    }

    func testPreselectOrder() {
        let anchor = RitualTaskFixture.task("Zebra", planned: day, minutes: 90)
        let tasks = [
            RitualTaskFixture.task("Beta", planned: day, minutes: 30),
            RitualTaskFixture.task("Alpha", planned: day, minutes: 30),
            RitualTaskFixture.task("No estimate", planned: day),
            RitualTaskFixture.task("Short", planned: day, minutes: 5),
            RitualTaskFixture.task("Due", due: DayCloseTestSupport.time(hour: 0), start: DayCloseTestSupport.time(hour: 0)),
            RitualTaskFixture.task("Timed", start: DayCloseTestSupport.time(hour: 15)),
            RitualTaskFixture.task("Must", planned: day, mustDo: true),
            anchor
        ]
        let order = ["Zebra", "Must", "Timed", "Due", "Short", "Alpha", "Beta", "No estimate"]

        for shuffled in [tasks, tasks.reversed()] {
            let listed = DayOpenScenarioBuilder.candidates(
                tasks: shuffled, anchorTaskID: anchor.id, day: day, calendar: calendar
            )
            XCTAssertEqual(listed.map(\.task.title), order)
            let picked = DayOpenScenarioBuilder.proposal(
                tasks: shuffled, anchorTaskID: anchor.id, day: day, calendar: calendar
            )
            XCTAssertEqual(picked.map(\.task.title), Array(order.prefix(3)))
        }
    }

    func testDueTodayIsProposed() async throws {
        let due = RitualTaskFixture.task("Pay rent", due: DayCloseTestSupport.time(hour: 17))
        let store = try makeStore([due])
        await store.load()

        XCTAssertEqual(store.openSelection, [due.id])
        XCTAssertTrue(store.earlier.isEmpty, "Due today is not from yesterday")
    }

    /// Easing back after time away picks two; the other tasks stay listed.
    func testPreselectionFollowsEasingBack() async throws {
        let suite = "DayOpenOrderTests.easing.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = DayCloseTestSupport.time(hour: 8)
        let calendar = self.calendar
        let store = try makeStore(["A", "B", "C", "D"].map { RitualTaskFixture.task($0, planned: day) })
        store.startDayPicks = { EasingBack.startDayPicks(now: now, defaults: defaults, calendar: calendar) }

        await store.load()
        XCTAssertEqual(store.openSelection.count, 3)

        try XCTUnwrap(EasingBack(daysAway: 5, returning: now, calendar: calendar)).begin(defaults: defaults)
        await store.load()
        XCTAssertEqual(store.openSelection.count, 2)
        XCTAssertEqual(store.openProposal.count, 4)
    }

    func testDragSetsTheCommittedOrder() async throws {
        let tasks = ["A", "B", "C"].map { RitualTaskFixture.task($0, planned: day) }
        let coordinator = KeepingScenarioCoordinator()
        let store = try makeStore(tasks, coordinator: coordinator)
        await store.load()

        store.moveOpenCandidate(tasks[2].id, to: tasks[0].id)
        await store.commitOpen()

        let applied = await coordinator.scenarios
        let order = applied.first?.proposedMutations.compactMap { mutation -> UUID? in
            guard case .saveTaskMetadata(_, let after) = mutation, after.commitmentLevel == .mustDo else { return nil }
            return after.taskID
        }
        XCTAssertEqual(order, [tasks[2].id, tasks[0].id, tasks[1].id])
        XCTAssertEqual(store.openReceiptText, "Day started · 3 tasks")
    }

    func testAMustDoTurnedOffIsNoLongerMustDo() async throws {
        let task = RitualTaskFixture.task("Must", planned: day, mustDo: true)
        let coordinator = KeepingScenarioCoordinator()
        let store = try makeStore([task], coordinator: coordinator)
        await store.load()

        store.toggleOpenSelection(task.id)
        await store.commitOpen()

        let applied = await coordinator.scenarios
        guard case .saveTaskMetadata(_, let after)? = applied.first?.proposedMutations.first else {
            return XCTFail("Expected the task to be written")
        }
        XCTAssertEqual(after.commitmentLevel, .standard)
        XCTAssertEqual(store.openReceiptText, "Day started")
    }

    func testATaskFromEarlierJoinsTheListPicked() async throws {
        let earlier = RitualTaskFixture.task("Old", planned: DayCloseTestSupport.yesterday)
        let store = try makeStore([earlier])
        await store.load()
        XCTAssertTrue(store.openProposal.isEmpty)

        store.pickEarlier(earlier.id)

        XCTAssertEqual(store.openProposal.map(\.id), [earlier.id])
        XCTAssertEqual(store.openSelection, [earlier.id])
        XCTAssertTrue(store.earlier.isEmpty)
    }
}
