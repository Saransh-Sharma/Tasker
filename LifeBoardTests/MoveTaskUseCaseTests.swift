import CoreData
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Runs against the real planning ledger, because the promise is that one
/// persisted receipt undoes the plan, the deadline and the move count together.
final class MoveTaskUseCaseTests: XCTestCase {
    private var tasks: CoreDataTaskDefinitionRepository!
    private var planning: CoreDataPlanningRepository!
    private var reader: CoreDataMovableTaskReader!
    private var move: MoveTaskUseCase!
    private let calendar = Calendar.current
    /// 10:00 today.
    private var now: Date { calendar.date(bySettingHour: 10, minute: 0, second: 0, of: Date())! }

    override func setUpWithError() throws {
        let container = NSPersistentContainer(name: "MoveTaskUseCaseTests", managedObjectModel: try PersistenceTestModel.model())
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { failure = $1 }
        if let failure { throw failure }
        tasks = CoreDataTaskDefinitionRepository(container: container)
        planning = CoreDataPlanningRepository(container: container)
        reader = CoreDataMovableTaskReader(container: container, planning: planning)
        move = MoveTaskUseCase(reader: reader, ledger: planning)
    }

    func testFutureDeadlineStaysArrivedMoves() async throws {
        let ahead = try await makeTask(planned: 0, due: day(4))
        let arrived = try await makeTask(planned: 0, due: day(0))
        let passed = try await makeTask(planned: -2, due: day(-2).addingTimeInterval(17 * 60 * 60))

        _ = try await move.move(taskIDs: [ahead, arrived, passed], to: .tomorrow, now: now)

        let stored = try await reader.movableTasks(ids: [ahead, arrived, passed])
        XCTAssertEqual(stored.map(\.state.dueDate), [day(4), day(1), day(1).addingTimeInterval(17 * 60 * 60)])
        XCTAssertEqual(stored.map { $0.planning.planningDay?.startDate() }, [day(1), day(1), day(1)])
    }

    func testSeveralTasksAreOneUndo() async throws {
        let ids = [
            try await makeTask(planned: 0, due: day(0)),
            try await makeTask(planned: -1, due: nil),
            try await makeTask(planned: nil, due: day(-3))
        ]
        let before = try await reader.movableTasks(ids: ids)

        let result = try await move.move(taskIDs: ids, to: .tomorrow, now: now)

        XCTAssertEqual(result.taskIDs, ids)
        XCTAssertEqual(result.receiptText, "3 tasks moved to Tomorrow")
        let receipts = try await planning.fetchMutationReceipts(since: nil)
        XCTAssertEqual(receipts.map(\.id), [try XCTUnwrap(result.receiptID)])
        XCTAssertEqual(receipts.first?.state, .applied)

        try await move.undo(result)
        let after = try await reader.movableTasks(ids: ids)
        XCTAssertEqual(after, before)
    }

    func testSameDayIsANoOp() async throws {
        let id = try await makeTask(planned: 1, due: day(-1))
        let before = try await reader.movableTasks(ids: [id])

        for destination in [MoveDestination.tomorrow, .day(day(1))] {
            let result = try await move.move(taskIDs: [id], to: destination, now: now)
            XCTAssertEqual(result, .unchanged)
        }

        let after = try await reader.movableTasks(ids: [id])
        XCTAssertEqual(after, before)
        let receipts = try await planning.fetchMutationReceipts(since: nil)
        XCTAssertTrue(receipts.isEmpty)
    }

    func testMoveCountGoesUpOnceAndUndoRestoresIt() async throws {
        let id = try await makeTask(planned: 0, due: day(0), moveCount: 2)
        let result = try await move.move(taskIDs: [id, id], to: .day(day(3)), now: now)
        let moved = try await reader.movableTasks(ids: [id])
        XCTAssertEqual(moved.first?.state.moveCount, 3)

        try await move.undo(result)
        let restored = try await reader.movableTasks(ids: [id])
        XCTAssertEqual(restored.first?.state.moveCount, 2)
        XCTAssertEqual(restored.first?.state.dueDate, day(0))
    }

    func testMovingKeepsTheTimeOfDay() async throws {
        let start = day(0).addingTimeInterval(15 * 60 * 60)
        let id = try await makeTask(planned: 0, due: nil, start: start)
        _ = try await move.move(taskIDs: [id], to: .tomorrow, now: now)
        let stored = try await reader.movableTasks(ids: [id])
        XCTAssertEqual(stored.first?.state.scheduledStartAt, calendar.date(bySettingHour: 15, minute: 0, second: 0, of: day(1)))
        XCTAssertEqual(stored.first?.duration, 45 * 60)
    }

    func testLaterTodayRunsSeveralTasksBackToBack() async throws {
        let ids = [try await makeTask(planned: 0, due: nil), try await makeTask(planned: 0, due: nil)]
        let start = now.addingTimeInterval(6 * 60 * 60)
        _ = try await move.move(taskIDs: ids, to: .laterToday(start: start), now: now)
        let stored = try await reader.movableTasks(ids: ids)
        XCTAssertEqual(stored.map(\.state.scheduledStartAt), [start, start.addingTimeInterval(30 * 60)])
    }

    func testLettingGoAndFinishingAreNotMoves() async throws {
        let released = try await makeTask(planned: 0, due: day(2))
        let finished = try await makeTask(planned: 0, due: day(0))
        _ = try await move.move(taskIDs: [released], to: .letGo, now: now)
        let result = try await move.move(taskIDs: [finished], to: .alreadyDone, now: now)
        XCTAssertEqual(result.receiptText, "Marked done")

        let stored = try await reader.movableTasks(ids: [released, finished])
        XCTAssertEqual(stored[0].planning.unscheduledDisposition, .archived)
        XCTAssertEqual(stored[0].state.dueDate, day(2))
        XCTAssertTrue(stored[1].isComplete)
        XCTAssertEqual(stored.map(\.state.moveCount), [0, 0])
    }

    func testDeletingIsUndoable() async throws {
        let id = try await makeTask(planned: 0, due: nil)
        let before = try await reader.movableTasks(ids: [id])
        let result = try await move.perform(.delete, taskIDs: [id], now: now)
        let open = try await planning.fetchOpenPlanningTasks()
        XCTAssertTrue(open.isEmpty)
        try await move.undo(result)
        let after = try await reader.movableTasks(ids: [id])
        XCTAssertEqual(after, before)
    }

    func testReceiptsNameTheDestination() throws {
        let calendar = DayCloseTestSupport.calendar
        // Friday 31 July 2026.
        let now = DayCloseTestSupport.time(hour: 10)
        let monday = try XCTUnwrap(calendar.date(byAdding: .day, value: 3, to: now))
        XCTAssertEqual(MoveDestination.today.receiptText(now: now, calendar: calendar), "Planned for Today")
        XCTAssertEqual(MoveDestination.day(now).receiptText(now: now, calendar: calendar), "Planned for Today")
        XCTAssertEqual(MoveDestination.day(monday).receiptText(now: now, calendar: calendar), "Moved to Mon, Aug 3")
        XCTAssertEqual(MoveDestination.day(monday).receiptText(count: 3, now: now, calendar: calendar), "3 tasks moved to Monday")
        XCTAssertEqual(MoveDestination.someday.receiptText(now: now, calendar: calendar), "Moved to Someday")
        XCTAssertEqual(MoveDestination.letGo.receiptText(now: now, calendar: calendar), "Let go")
    }

    private func day(_ offset: Int) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: Date())!)
    }

    private func makeTask(planned: Int?, due: Date?, start: Date? = nil, moveCount: Int = 0) async throws -> UUID {
        var request = CreateTaskDefinitionRequest(title: "Pay rent", projectID: ProjectConstants.inboxProjectID)
        request.plannedDate = planned.map(day)
        request.dueDate = due
        request.scheduledStartAt = start
        request.scheduledEndAt = start?.addingTimeInterval(45 * 60)
        request.replanCount = moveCount
        let task: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            tasks.create(request: request) { continuation.resume(with: $0) }
        }
        return task.id
    }
}
