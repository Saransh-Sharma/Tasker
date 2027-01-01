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

    func testEveningCarryBindsToRitualDateAcrossMidnight() async throws {
        struct SixCompletions: DayCloseCompletionReading {
            func completions(on day: DateInterval) async throws -> [DayCloseCompletionMark] {
                (1...6).map { index in
                    DayCloseCompletionMark(id: UUID(), title: "Done \(index)", completedAt: day.start.addingTimeInterval(3600))
                }
            }
        }
        let calendar = Calendar.current
        let dec31 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31)))
        let jan1 = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: dec31))
        let oneAM = jan1.addingTimeInterval(3600)
        let due = dec31.addingTimeInterval(19 * 3600)
        let reminder = due.addingTimeInterval(-600)
        var request = CreateTaskDefinitionRequest(title: "Review release", projectID: ProjectConstants.inboxProjectID)
        request.plannedDate = dec31
        request.dueDate = due
        request.alertReminderTime = reminder
        let created: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            store.tasks.create(request: request) { continuation.resume(with: $0) }
        }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        func screen(_ date: Date) -> DayCloseStore {
            let result = DayCloseStore(
                reader: store.planning, completions: SixCompletions(),
                scenarios: DefaultPlanningScenarioCoordinator(planning: store.planning, mutations: store.planning),
                day: PlanningDay(date: RitualWindow.day(for: date, calendar: calendar)),
                calendar: calendar, closureLog: DayLoopClosureLog(defaults: defaults), draftDefaults: defaults
            )
            result.moveTasks = store.moves
            return result
        }
        let original = screen(dec31.addingTimeInterval(23 * 3600))
        await original.load()
        XCTAssertEqual(original.taskFacts.done, 6)
        original.record(.tomorrow, for: created.id)
        let resumed = screen(oneAM)
        await resumed.load()
        XCTAssertEqual(resumed.decisions[created.id], .tomorrow)
        XCTAssertEqual(resumed.carryLabel(now: oneAM), "Today")
        XCTAssertEqual(resumed.carryDay, PlanningDay(date: jan1))
        await resumed.close(now: oneAM)
        await resumed.close(now: oneAM.addingTimeInterval(1))
        let row = try await store.stored(created.id)
        let definition = try await store.definition(created.id)
        let receipts = try await store.appliedReceipts()
        XCTAssertEqual(receipts.map(\.receipt.source), [original.receiptSource])
        XCTAssertEqual(row.planning.planningDay, PlanningDay(date: jan1))
        XCTAssertEqual(row.state.moveCount, 1)
        XCTAssertEqual(row.state.dueDate, due)
        XCTAssertEqual(definition.alertReminderTime, reminder)
    }

    func testCloseDayReconcilesAnAppliedBatchAfterProcessLoss() async throws {
        var ids: [UUID] = []
        for _ in 0..<9 { ids.append(try await store.makeTask(planned: 0, due: store.day(4))) }
        let before = try await store.moves.tasks(ids: ids)
        let original = try makeScreen(retrospectiveDay: nil)
        await original.load()
        for (index, id) in ids.enumerated() { original.record(index < 6 ? .tomorrow : .someday, for: id) }
        await original.close()
        let applied = try XCTUnwrap(original.appliedReceipt)
        XCTAssertEqual(applied.movedTaskCount, 9)
        let log = DayLoopClosureLog(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        log.clearClosed(store.day(0))
        let resumed = try makeScreen(retrospectiveDay: nil)
        await resumed.load()
        XCTAssertEqual(resumed.appliedReceipt?.id, applied.id)
        XCTAssertEqual(log.closedStamps().count, 1)
        XCTAssertEqual(resumed.taskFacts.moved, 9)
        let moved = try await store.moves.tasks(ids: ids)
        XCTAssertTrue(moved.prefix(6).allSatisfy { $0.isPlanned(on: store.day(1), calendar: .current) })
        XCTAssertTrue(moved.suffix(3).allSatisfy { $0.rests(as: .someday, calendar: .current) })
        await resumed.close()
        let receipts = try await store.appliedReceipts()
        XCTAssertEqual(receipts.map(\.id), [applied.id])
        await resumed.undoClose()
        XCTAssertTrue(log.closedStamps().isEmpty)
        XCTAssertFalse(resumed.alreadyClosed)
        let restored = try await store.moves.tasks(ids: ids)
        XCTAssertEqual(restored, before)
    }

    func testOpenDayReordersFourPrioritiesAndRestoresPreviousRanks() async throws {
        let yesterday = PlanningDay(date: store.day(-1))
        let empty = try makeScreen(retrospectiveDay: yesterday)
        await empty.load()
        await empty.commitToday()
        XCTAssertEqual(empty.openReceipt?.plannedTaskCount, 0)
        let deliberate = try await store.appliedReceipts()
        XCTAssertEqual(deliberate.count, 1)
        await empty.undoOpen()

        for _ in 0..<4 { _ = try await store.makeTask(planned: 0, due: store.day(4)) }
        let open = try makeScreen(retrospectiveDay: yesterday)
        open.startDayPicks = { 2 }
        await open.load()
        XCTAssertEqual(open.openSelection.count, 2)
        let ids = open.openProposal.map(\.id)
        guard ids.count == 4 else { return XCTFail("Expected four offered tasks") }
        let before = try await store.moves.tasks(ids: ids)
        for id in ids where !open.openSelection.contains(id) { open.toggleOpenSelection(id) }
        open.moveOpenCandidate(ids[2], to: ids[0])
        open.moveOpenCandidate(ids[3], to: ids[0])
        let ordered = [ids[2], ids[3], ids[0], ids[1]]
        XCTAssertEqual(open.openProposal.map(\.id), ordered)
        let first = _Concurrency.Task { await open.commitToday() }
        let second = _Concurrency.Task { await open.commitToday() }
        await first.value
        await second.value
        let committed = try await store.appliedReceipts()
        XCTAssertEqual(committed.count, 1)
        let ranked = try await store.moves.tasks(ids: ordered)
        XCTAssertEqual(ranked.map(\.planning.pinOrder), [0, 1, 2, 3])
        XCTAssertTrue(ranked.allSatisfy { $0.planning.commitmentLevel == .mustDo })
        await open.undoOpen()
        let restored = try await store.moves.tasks(ids: ids)
        XCTAssertEqual(restored, before)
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
