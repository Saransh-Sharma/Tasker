import XCTest
@testable import LifeBoard

@MainActor
final class RecoveryActionsTests: XCTestCase {
    private actor Spy {
        private(set) var ran: [RecoveryStatus.Recovery] = []
        private var failuresLeft: Int

        init(failures: Int = 0) { failuresLeft = failures }

        func run(_ recovery: RecoveryStatus.Recovery, count: Int) throws -> Int {
            ran.append(recovery)
            if failuresLeft > 0 {
                failuresLeft -= 1
                throw CocoaError(.fileWriteUnknown)
            }
            return count
        }
    }

    func testEveryOfferedRebuildRunsItsOperation() async {
        let offered = RecoveryStatusService(
            storeMode: { .fullSync },
            journalIndex: { .needsRebuild },
            notesIndex: { .needsRebuild },
            pendingJobCount: { 0 }
        ).status().areas.compactMap(\.recovery)
        XCTAssertEqual(offered, [.rebuildJournalIndex, .rebuildNotesIndex])

        let spy = Spy()
        for recovery in offered {
            XCTAssertTrue(RecoveryActions.live.canRun(recovery), "\(recovery) is offered with nothing behind it")

            let runner = RecoveryRunner(actions: RecoveryActions(operations: [
                recovery: { try await spy.run(recovery, count: 412) }
            ]))
            let succeeded = await runner.run(recovery)

            XCTAssertTrue(succeeded)
            guard case .done(_, let receipt) = runner.phase else { return XCTFail("No receipt for \(recovery)") }
            XCTAssertTrue(receipt.contains("412"), receipt)
        }
        let ran = await spy.ran
        XCTAssertEqual(ran, offered)
    }

    func testAnActionWithNoOperationIsNotOffered() async {
        let runner = RecoveryRunner(actions: .live)
        XCTAssertFalse(runner.canRun(.rebuildHomeProjections))
        let succeeded = await runner.run(.rebuildHomeProjections)
        XCTAssertFalse(succeeded)
        XCTAssertEqual(runner.phase, .idle)
    }

    func testFailedRebuildReportsAndCanRetry() async {
        let spy = Spy(failures: 1)
        let runner = RecoveryRunner(actions: RecoveryActions(operations: [
            .rebuildNotesIndex: { try await spy.run(.rebuildNotesIndex, count: 1) }
        ]))

        let first = await runner.run(.rebuildNotesIndex)
        XCTAssertFalse(first)
        XCTAssertEqual(runner.phase, .failed(.rebuildNotesIndex, "Couldn’t rebuild notes search."))

        let second = await runner.run(.rebuildNotesIndex)
        XCTAssertTrue(second)
        XCTAssertEqual(runner.phase, .done(.rebuildNotesIndex, "Notes search rebuilt · 1 note"))
    }
}
