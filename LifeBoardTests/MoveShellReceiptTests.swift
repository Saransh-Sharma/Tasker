import XCTest
@testable import LifeBoard

/// A widget snooze is made outside the app; the shell shows it with Undo.
@MainActor
final class MoveShellReceiptTests: XCTestCase {
    func testWidgetSnoozeReceiptUndoesTheMove() async throws {
        let store = try MoveTestStore()
        let id = try await store.makeTask(planned: 0, due: store.day(0))
        let before = try await store.stored(id)
        let result = try await store.moves.move(
            taskIDs: [id], to: .laterToday(start: Date().addingTimeInterval(15 * 60)), settlesInPlace: true
        )
        let router = try makeRouter()
        router.showMove(result, using: store.moves)

        let receipt = try XCTUnwrap(router.shellReceipt)
        XCTAssertEqual(receipt.message, result.receiptText)
        let undone = await receipt.undo?()
        XCTAssertEqual(undone, true)
        let after = try await store.stored(id)
        XCTAssertEqual(after, before)
    }

    func testNothingShowsWhenNothingMoved() throws {
        let router = try makeRouter()
        router.showMove(.unchanged, using: try MoveTestStore().moves)
        XCTAssertNil(router.shellReceipt)
    }

    private func makeRouter() throws -> AppRouter {
        AppRouter(defaults: try XCTUnwrap(UserDefaults(suiteName: "MoveShellReceiptTests.\(UUID().uuidString)")))
    }
}
