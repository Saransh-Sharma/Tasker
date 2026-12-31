import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// `RescheduleTaskDefinitionUseCase`: a widget snooze, a Tomorrow in Eva's
/// chat, and task detail opened from there.
final class RescheduleMoveTests: XCTestCase {
    private var store: MoveTestStore!
    private var reschedule: RescheduleTaskDefinitionUseCase!

    override func setUpWithError() throws {
        store = try MoveTestStore()
        reschedule = RescheduleTaskDefinitionUseCase(repository: store.tasks)
        reschedule.moveTasks = store.moves
    }

    func testRescheduleKeepsAFutureDeadline() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(5))
        let returned = try await run(reschedule, id, to: store.day(1))
        XCTAssertEqual(returned.dueDate, store.day(5))
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.dueDate, store.day(5))
        XCTAssertEqual(task.planning.planningDay?.startDate(), store.day(1))
        XCTAssertNil(task.state.scheduledStartAt)
    }

    func testRescheduleMovesAnArrivedDeadline() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(0))
        let start = store.time(15, on: 1)
        _ = try await run(reschedule, id, to: start)
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.dueDate, start)
        XCTAssertEqual(task.state.scheduledStartAt, start)
        let receipts = try await store.appliedReceipts()
        XCTAssertEqual(receipts.count, 1)
    }

    /// Both with and without the planning store.
    func testRescheduleToNoDateKeepsAFutureDeadline() async throws {
        for useCase in [reschedule!, RescheduleTaskDefinitionUseCase(repository: store.tasks)] {
            let id = try await store.makeTask(planned: 0, due: store.day(5))
            _ = try await run(useCase, id, to: nil)
            let task = try await store.stored(id)
            XCTAssertEqual(task.state.dueDate, store.day(5))
            XCTAssertNil(task.planning.planningDay)
        }
    }

    func testRescheduleToNoDateClearsAnArrivedDeadline() async throws {
        for useCase in [reschedule!, RescheduleTaskDefinitionUseCase(repository: store.tasks)] {
            let id = try await store.makeTask(planned: 0, due: store.day(-1))
            _ = try await run(useCase, id, to: nil)
            let task = try await store.stored(id)
            XCTAssertNil(task.state.dueDate)
        }
    }

    func testRescheduleAllIsOneChangeWithOneUndo() async throws {
        let ids = [
            try await store.makeTask(planned: -1, due: store.day(5)),
            try await store.makeTask(planned: -1, due: store.day(-1))
        ]
        let count: Int = try await withCheckedThrowingContinuation { continuation in
            reschedule.execute(taskIDs: ids, newDate: store.day(0)) { continuation.resume(with: $0) }
        }
        XCTAssertEqual(count, 2)
        let moved = try await store.moves.tasks(ids: ids)
        XCTAssertEqual(moved.map(\.state.dueDate), [store.day(5), store.day(0)])
        XCTAssertEqual(moved.map(\.state.scheduledStartAt), [nil, nil], "Today, not a clock time")
        let receipts = try await store.appliedReceipts()
        XCTAssertEqual(receipts.count, 1)
        try await store.planning.undo(receiptID: try XCTUnwrap(receipts.first?.id))
        let restored = try await store.moves.tasks(ids: ids)
        XCTAssertEqual(restored.map(\.state.dueDate), [store.day(5), store.day(-1)])
    }

    private func run(_ useCase: RescheduleTaskDefinitionUseCase, _ id: UUID, to date: Date?) async throws -> TaskDefinition {
        try await withCheckedThrowingContinuation { continuation in
            useCase.execute(taskID: id, newDate: date) { continuation.resume(with: $0) }
        }
    }
}
