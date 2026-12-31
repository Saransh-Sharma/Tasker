import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Eva's defer, schedule, update and drop used to write the new date over
/// every deadline, and their Undo left the plan behind.
final class EvaMoveDeadlineTests: XCTestCase {
    private var store: MoveTestStore!

    override func setUpWithError() throws { store = try MoveTestStore() }

    func testEvaDeferKeepsAFutureDeadline() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(5))
        _ = try await store.run([.deferTask(taskID: id, targetDate: store.day(1), reason: .userRequested)])
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.dueDate, store.day(5))
        XCTAssertEqual(task.planning.planningDay?.startDate(), store.day(1))
    }

    func testEvaDeferMovesAnArrivedDeadline() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(-2))
        _ = try await store.run([.deferTask(taskID: id, targetDate: store.day(1), reason: .userRequested)])
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.dueDate, store.day(1))
        XCTAssertEqual(task.state.moveCount, 1)
    }

    func testEvaDeferGivesNoDeadlineToATaskWithoutOne() async throws {
        let id = try await store.makeTask(planned: 0, due: nil)
        _ = try await store.run([.deferTask(taskID: id, targetDate: store.day(1), reason: .userRequested)])
        let task = try await store.stored(id)
        XCTAssertNil(task.state.dueDate)
    }

    /// Eva fills the deadline with the start when she only means the time.
    func testEvaScheduleKeepsAFutureDeadline() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(5))
        let start = store.time(15, on: 1)
        _ = try await store.run([schedule(id, at: start, due: start)])
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.dueDate, store.day(5))
        XCTAssertEqual(task.state.scheduledStartAt, start)
        XCTAssertEqual(task.planning.planningDay?.startDate(), store.day(1))
    }

    func testEvaScheduleMovesAnArrivedDeadline() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(0))
        let start = store.time(15, on: 1)
        _ = try await store.run([schedule(id, at: start, due: nil)])
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.dueDate, start)
    }

    func testEvaScheduleSetsADeadlineThePersonAskedFor() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(5))
        _ = try await store.run([schedule(id, at: store.time(15, on: 1), due: store.day(3))])
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.dueDate, store.day(3))
        XCTAssertEqual(task.planning.planningDay?.startDate(), store.day(1))
    }

    func testEvaDropKeepsAFutureDeadline() async throws {
        for destination in [AssistantDropDestination.inbox, .later, .someday] {
            let id = try await store.makeTask(planned: 0, due: store.day(5))
            _ = try await store.run([.dropTaskFromToday(taskID: id, destination: destination, reason: "")])
            let task = try await store.stored(id)
            XCTAssertEqual(task.state.dueDate, store.day(5), destination.rawValue)
            XCTAssertNil(task.planning.planningDay, destination.rawValue)
        }
    }

    /// Nowhere to move to, so a deadline that has arrived is cleared.
    func testEvaDropClearsAnArrivedDeadline() async throws {
        for destination in [AssistantDropDestination.inbox, .later, .someday] {
            let id = try await store.makeTask(planned: 0, due: store.day(-1))
            _ = try await store.run([.dropTaskFromToday(taskID: id, destination: destination, reason: "")])
            let task = try await store.stored(id)
            XCTAssertNil(task.state.dueDate, destination.rawValue)
        }
    }

    /// `updateTask` with a date is a deadline edit, not a move.
    func testEvaUpdateSetsOnlyTheDeadlineItWasGiven() async throws {
        let renamed = try await store.makeTask(planned: 0, due: store.day(5))
        let edited = try await store.makeTask(planned: 0, due: store.day(5))
        _ = try await store.run([
            .updateTask(taskID: renamed, title: "Pay the rent", dueDate: nil),
            .updateTask(taskID: edited, title: nil, dueDate: store.day(7))
        ])
        let first = try await store.stored(renamed)
        let second = try await store.stored(edited)
        XCTAssertEqual(first.state.dueDate, store.day(5))
        XCTAssertEqual(second.state.dueDate, store.day(7))
    }

    func testOneUndoPutsTheWholeRunBack() async throws {
        let first = try await store.makeTask(planned: 0, due: store.day(-1))
        let second = try await store.makeTask(planned: 0, due: store.day(5), start: store.time(15, on: 0))
        try await store.makeBlock(for: first, at: store.time(15, on: 0))
        let before = [try await store.stored(first), try await store.stored(second)]

        let run = try await store.run([
            .deferTask(taskID: first, targetDate: store.day(2), reason: .userRequested),
            .dropTaskFromToday(taskID: second, destination: .later, reason: "")
        ])
        let moved = try await store.blockStarts()
        XCTAssertEqual(moved, [store.time(15, on: 2)])

        try await store.undoRun(run)

        let after = [try await store.stored(first), try await store.stored(second)]
        XCTAssertEqual(after.map(\.state), before.map(\.state))
        XCTAssertEqual(after.map(\.planning.planningDay), before.map(\.planning.planningDay))
        let blocks = try await store.blockStarts()
        XCTAssertEqual(blocks, [store.time(15, on: 0)])
        let receipts = try await store.appliedReceipts()
        XCTAssertTrue(receipts.isEmpty)
    }

    /// The second command names a task that does not exist, so the first is
    /// taken back, plan included.
    func testAFailedRunPutsTheMoveBack() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(-1))
        let before = try await store.stored(id)
        do {
            _ = try await store.run([
                .deferTask(taskID: id, targetDate: store.day(2), reason: .userRequested),
                .deferTask(taskID: UUID(), targetDate: store.day(2), reason: .userRequested)
            ])
            XCTFail("Expected the run to fail")
        } catch {
            let after = try await store.stored(id)
            XCTAssertEqual(after.state, before.state)
            XCTAssertEqual(after.planning.planningDay, before.planning.planningDay)
        }
    }

    private func schedule(_ id: UUID, at start: Date, due: Date?) -> AssistantCommand {
        .updateTaskSchedule(
            taskID: id,
            scheduledStartAt: start,
            scheduledEndAt: start.addingTimeInterval(30 * 60),
            estimatedDuration: 30 * 60,
            dueDate: due
        )
    }
}
