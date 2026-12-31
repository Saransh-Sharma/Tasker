import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Close the day and Start the day used to move the plan alone: a task due
/// today still read as due after being sent to tomorrow, and its time block
/// stayed on the old day.
@MainActor
final class DayLoopMoveTests: XCTestCase {
    private var store: MoveTestStore!
    private var suiteName = ""

    override func setUp() async throws {
        store = try MoveTestStore()
        suiteName = "DayLoopMoveTests.\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func testCloseTheDayKeepsAFutureDeadline() async throws {
        let carried = try await store.makeTask(planned: 0, due: store.day(5))
        let released = try await store.makeTask(planned: 0, due: store.day(5))
        try await close([carried: .tomorrow, released: .release])
        let tasks = [try await store.stored(carried), try await store.stored(released)]
        XCTAssertEqual(tasks.map(\.state.dueDate), [store.day(5), store.day(5)])
        XCTAssertEqual(tasks[0].planning.planningDay?.startDate(), store.day(1))
        XCTAssertEqual(tasks[1].planning.unscheduledDisposition, .archived)
    }

    func testCloseTheDayMovesAnArrivedDeadline() async throws {
        let carried = try await store.makeTask(planned: 0, due: store.day(0))
        let shelved = try await store.makeTask(planned: 0, due: store.day(0))
        try await store.makeBlock(for: carried, at: store.time(15, on: 0))
        try await store.makeBlock(for: shelved, at: store.time(17, on: 0))
        let before = [try await store.stored(carried), try await store.stored(shelved)]

        let screen = try await close([carried: .tomorrow, shelved: .someday])

        let moved = [try await store.stored(carried), try await store.stored(shelved)]
        XCTAssertEqual(moved.map(\.state.dueDate), [store.day(1), nil])
        XCTAssertEqual(moved.map(\.state.moveCount), [1, 1])
        let blocks = try await store.blockStarts()
        XCTAssertEqual(blocks, [store.time(15, on: 1)])
        let receipts = try await store.appliedReceipts()
        XCTAssertEqual(receipts.map(\.receipt.source), [screen.receiptSource])

        await screen.undoClose()
        let after = [try await store.stored(carried), try await store.stored(shelved)]
        XCTAssertEqual(after, before)
        let restored = try await store.blockStarts()
        XCTAssertEqual(Set(restored), [store.time(15, on: 0), store.time(17, on: 0)])
    }

    func testStartTheDayKeepsAFutureDeadline() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(5))
        try await start()
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.dueDate, store.day(5))
        XCTAssertEqual(task.planning.commitmentLevel, .mustDo)
    }

    /// Carried here last night, still due the day before.
    func testStartTheDayMovesAnArrivedDeadline() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(-1))
        try await start()
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.dueDate, store.day(0))
        XCTAssertEqual(task.state.moveCount, 0, "It was already on today")
        let receipts = try await store.appliedReceipts()
        XCTAssertEqual(receipts.count, 1)
    }

    @discardableResult
    private func close(_ decisions: [UUID: DayCloseDirection]) async throws -> DayCloseStore {
        let screen = try makeScreen(retrospectiveDay: nil)
        await screen.load()
        for (id, direction) in decisions { screen.record(direction, for: id) }
        await screen.close()
        XCTAssertTrue(screen.alreadyClosed)
        return screen
    }

    private func start() async throws {
        let screen = try makeScreen(retrospectiveDay: PlanningDay(date: store.day(-1)))
        await screen.load()
        await screen.commitOpen()
        XCTAssertTrue(screen.alreadyCommitted)
    }

    private func makeScreen(retrospectiveDay: PlanningDay?) throws -> DayCloseStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let screen = DayCloseStore(
            reader: store.planning,
            scenarios: DefaultPlanningScenarioCoordinator(planning: store.planning, mutations: store.planning),
            day: PlanningDay(date: Date()),
            retrospectiveDay: retrospectiveDay,
            closureLog: DayLoopClosureLog(defaults: defaults),
            proposalSignalStore: SilentProposalSignalStore(),
            automaticStarts: DayOpenAutoStartLog(defaults: defaults)
        )
        screen.moveTasks = store.moves
        return screen
    }
}
