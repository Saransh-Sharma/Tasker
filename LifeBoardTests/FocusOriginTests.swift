import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Leaving a session goes back to where it was started.
final class FocusOriginTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "FocusOriginTests"

    func testTheBarHoldsOneWayOut() {
        XCTAssertEqual(FocusExit(origin: .plan), .back, "Pushed on Plan, so Back is enough")
        XCTAssertEqual(FocusExit(origin: .home), .close, "Back would land on Plan, not where it started")
    }

    override func setUpWithError() throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testTheButtonNamesTheOrigin() {
        let id = UUID()
        FocusOrigin.remember(.home, for: id, defaults: defaults)
        XCTAssertEqual(FocusOrigin.returnTitle(FocusOrigin.origin(of: id, defaults: defaults)), "Back to Home")
    }

    func testSavedStripShowsFocusedDurationExcludingPausesAndNeverTheTarget() {
        let start = Date()
        let session = FocusSessionV2(targetDuration: 1500, state: .running, startedAt: start)
        XCTAssertNil(FocusSurfaceDialSection.savedDuration(session))
        let receipt = FocusExecutionReceipt(
            sessionID: session.id, taskID: nil, timeBlockID: nil, targetDuration: 1500,
            actualFocusedDuration: 900, interruptionCount: 1, outcome: .completed,
            energyAfter: nil, reflection: nil, startedAt: start, endedAt: start.addingTimeInterval(1200)
        )
        XCTAssertEqual(FocusSurfaceDialSection.savedDuration(session.settled(with: receipt)), LifeBoardDuration.text(seconds: 900))
    }

    func testAnUnknownSessionGoesBackToPlan() {
        FocusOrigin.remember(.home, for: UUID(), defaults: defaults)
        XCTAssertEqual(FocusOrigin.returnTitle(FocusOrigin.origin(of: UUID(), defaults: defaults)), "Back to Plan")
    }

    func testQuickStartRecordsTheOriginOnlyWhenItStarts() async throws {
        let fixture = FocusCommandsFixture()
        defer { fixture.removeFiles() }
        let quickStart = FocusQuickStart(commands: fixture.commands)
        let first = await quickStart.start(taskID: UUID(), estimate: nil, origin: .home)
        let sessionID = try XCTUnwrap(first.sessionID)
        XCTAssertEqual(FocusOrigin.origin(of: sessionID), .home)

        // Opening the running session from Plan leaves its origin alone.
        let second = await quickStart.start(taskID: UUID(), estimate: nil, origin: .plan)
        XCTAssertEqual(second, .alreadyRunning(sessionID))
        XCTAssertEqual(FocusOrigin.origin(of: sessionID), .home)
    }
}
