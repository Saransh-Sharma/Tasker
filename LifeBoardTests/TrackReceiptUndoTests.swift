import XCTest
@testable import LifeBoard

/// `ReceiptBar` calls `undo()`, which starts a task, then `onDismiss()` before
/// that task can run. Each test repeats that order.
@MainActor
final class TrackReceiptUndoTests: XCTestCase {
    func testWaterUndoSurvivesTheReceiptClosing() async throws {
        let store = try await makeStore()
        await store.quickAddHydration(500)
        await store.quickAddHydration(250)
        XCTAssertEqual(store.snapshot.hydrationAmountMilliliters, 750)
        XCTAssertNotNil(store.hydrationReceipt)

        let undo = _Concurrency.Task { await store.undoLastHydration() }
        store.clearHydrationReceipt()
        await undo.value

        XCTAssertNil(store.hydrationReceipt)
        XCTAssertEqual(store.snapshot.hydrationAmountMilliliters, 500)
    }

    func testDeletionUndoSurvivesTheReceiptClosing() async throws {
        let store = try await makeStore()
        let added = await store.quickAddHydration(250)
        let log = try XCTUnwrap(added)
        await store.deleteHydration(log, offersUndo: true)
        XCTAssertTrue(store.hydrationLogs.isEmpty)
        XCTAssertNotNil(store.deletionReceipt)

        let undo = _Concurrency.Task { await store.undoDeletion() }
        store.clearDeletionReceipt()
        await undo.value

        XCTAssertNil(store.deletionReceipt)
        XCTAssertEqual(store.hydrationLogs.map(\.id), [log.id])
    }

    private func makeStore() async throws -> TrackFoundationStore {
        let repositories = try await TrackTestRepository.makePair()
        return TrackFoundationStore(
            repository: repositories.track,
            phaseIIRepository: repositories.phaseII,
            correctionReceiptRepository: TrackTestRepository.makeReceipts()
        )
    }
}
