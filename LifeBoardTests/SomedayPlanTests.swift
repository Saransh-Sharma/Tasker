import LifeBoardDomain
import XCTest
@testable import LifeBoard

@MainActor
final class SomedayPlanTests: XCTestCase {
    func testPlanThenUndoPreservesEarlierDeadlineAndDoesNotMoveABlock() async throws {
        let store = try MoveTestStore()
        let due = store.time(10, on: 2)
        let id = try await store.makeTask(planned: 0, due: due)
        _ = try await store.moves.move(taskIDs: [id], to: .someday)
        let original = try await store.stored(id)
        let day = store.time(9, on: 3)
        let block = store.time(12, on: 4)
        try await store.makeBlock(for: id, at: block)
        let result = try await store.moves.planDeadline(taskID: id, dueDate: due, now: day)
        let receiptID = try XCTUnwrap(result.receiptID)
        let after = try await store.stored(id)
        XCTAssertTrue(after.isPlanned(on: day, calendar: .current))
        XCTAssertEqual(after.state, original.state)
        let starts = try await store.blockStarts()
        XCTAssertEqual(starts, [block])
        let fresh = try await store.moves.canUndoDeadline(receiptID: receiptID, taskID: id)
        XCTAssertTrue(fresh)
        try await store.moves.undo(result)
        let restored = try await store.stored(id)
        XCTAssertEqual(restored, original)
    }

    func testStaleTapAndStaleUndoDoNotRetarget() async throws {
        let store = try MoveTestStore()
        let due = store.time(14, on: 1)
        let now = store.time(10, on: 1)
        let id = try await store.makeTask(planned: 0, due: due)
        _ = try await store.moves.move(taskIDs: [id], to: .someday)
        let early = try await store.moves.planDeadline(taskID: id, dueDate: due, now: store.day(0))
        let old = try await store.moves.planDeadline(taskID: id, dueDate: store.day(1), now: now)
        XCTAssertEqual(early, .unchanged)
        XCTAssertEqual(old, .unchanged)
        let applied = try await store.moves.planDeadline(taskID: id, dueDate: due, now: now)
        let receipt = try XCTUnwrap(applied.receiptID)
        let duplicate = try await store.moves.planDeadline(taskID: id, dueDate: due, now: now)
        XCTAssertEqual(duplicate, .unchanged)
        _ = try await store.moves.move(taskIDs: [id], to: .day(store.day(5)), now: now)
        let fresh = try await store.moves.canUndoDeadline(receiptID: receipt, taskID: id)
        XCTAssertFalse(fresh)
    }

    func testStaleEveningReplySkipsSomedayAndTasksMovedElsewhere() async throws {
        let store = try MoveTestStore()
        let tonight = store.time(20, on: 2)
        let filed = try await store.makeTask(planned: 0, due: store.time(14, on: 2))
        _ = try await store.moves.move(taskIDs: [filed], to: .someday)
        let gone = try await store.makeTask(planned: 5, due: nil)
        let open = try await store.makeTask(planned: 2, due: nil)
        let result = try await EveningMoveReply(moves: store.moves).move([filed, gone, open], from: tonight, now: tonight)
        XCTAssertEqual(result.result.taskIDs, [open])
        let unchanged = try await store.stored(filed)
        XCTAssertTrue(unchanged.rests(as: .someday, calendar: .current))
        XCTAssertEqual(unchanged.state.dueDate, store.time(14, on: 2))
    }
}
