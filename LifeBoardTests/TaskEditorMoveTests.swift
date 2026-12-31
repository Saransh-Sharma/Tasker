import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// "Tomorrow" on the task screen.
@MainActor
final class TaskEditorMoveTests: XCTestCase {
    private var store: MoveTestStore!

    override func setUp() async throws { store = try MoveTestStore() }

    func testTaskEditorKeepsAFutureDeadline() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(5), start: store.time(15, on: 0))
        let result = try await TaskRouteView.moveToTomorrow(id, using: store.moves)
        XCTAssertEqual(result.receiptText, "Moved to Tomorrow")
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.dueDate, store.day(5))
        XCTAssertEqual(task.state.scheduledStartAt, store.time(15, on: 1))
    }

    func testTaskEditorMovesAnArrivedDeadline() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(0))
        try await store.makeBlock(for: id, at: store.time(15, on: 0))
        let before = try await store.stored(id)

        let result = try await TaskRouteView.moveToTomorrow(id, using: store.moves)
        let moved = try await store.stored(id)
        XCTAssertEqual(moved.state.dueDate, store.day(1))
        let blocks = try await store.blockStarts()
        XCTAssertEqual(blocks, [store.time(15, on: 1)])

        try await store.moves.undo(result)
        let after = try await store.stored(id)
        XCTAssertEqual(after, before)
        let restored = try await store.blockStarts()
        XCTAssertEqual(restored, [store.time(15, on: 0)])
    }
}
