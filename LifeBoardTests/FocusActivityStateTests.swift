import XCTest
@testable import LifeBoard

/// What the Live Activity shows, and when it leaves.
final class FocusActivityStateTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let hour: TimeInterval = 3_600

    private func step(_ session: FocusSessionV2, after elapsed: TimeInterval) -> FocusActivityLifecycle.Step {
        FocusActivityLifecycle.step(for: session, companion: nil, now: start.addingTimeInterval(elapsed))
    }

    private func phase(_ session: FocusSessionV2, after elapsed: TimeInterval) -> String {
        FocusActivityLifecycle.phase(for: session, companion: nil, now: start.addingTimeInterval(elapsed))
    }

    func testRunningGoesStaleAtItsPlannedEnd() {
        let session = FocusSessionV2(targetDuration: 1_800, startedAt: start)
        XCTAssertEqual(step(session, after: 600), .show(staleDate: start.addingTimeInterval(1_800)))
    }

    func testStopwatchHasNoEnd() {
        let session = FocusSessionV2(targetDuration: 0, startedAt: start)
        XCTAssertEqual(phase(session, after: 7 * hour), "running")
        // Its only date is the system's own limit, not an end.
        XCTAssertEqual(step(session, after: 7 * hour), .show(staleDate: start.addingTimeInterval(8 * hour)))
    }

    func testStopwatchPastTheSystemLimitEndsStillFocusing() {
        let session = FocusSessionV2(targetDuration: 0, startedAt: start)
        XCTAssertEqual(step(session, after: 8 * hour), .end(leavesAt: nil))
        XCTAssertEqual(phase(session, after: 8 * hour), "stillFocusing")

        let paused = FocusSessionV2(
            targetDuration: 0, state: .paused, startedAt: start, pausedAt: start.addingTimeInterval(hour)
        )
        XCTAssertEqual(phase(paused, after: 9 * hour), "paused")
    }

    func testEndedLeavesAfterFifteenMinutes() {
        let ended = FocusSessionV2(
            targetDuration: 1_800, state: .ended, startedAt: start, endedAt: start.addingTimeInterval(1_800)
        )
        let leaves = start.addingTimeInterval(1_800 + 15 * 60)
        XCTAssertEqual(step(ended, after: 1_800), .end(leavesAt: leaves))
        // A later sync does not keep it up longer.
        XCTAssertEqual(step(ended, after: 2_400), .end(leavesAt: leaves))
    }

    func testSpentSessionReadsDoneAndLeavesToo() {
        let spent = FocusSessionV2(
            targetDuration: 1_800, state: .paused, startedAt: start, pausedAt: start.addingTimeInterval(1_800)
        )
        XCTAssertEqual(phase(spent, after: 2_000), "ended")
        XCTAssertEqual(step(spent, after: 2_000), .end(leavesAt: start.addingTimeInterval(1_800 + 15 * 60)))
    }

    func testAnEarlyPauseStaysUp() {
        let paused = FocusSessionV2(
            targetDuration: 1_800, state: .paused, startedAt: start, pausedAt: start.addingTimeInterval(600)
        )
        XCTAssertEqual(phase(paused, after: 900), "paused")
        XCTAssertEqual(step(paused, after: 900), .show(staleDate: nil))
    }

    func testPomodoroNeverGoesStale() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        let companion = FocusSessionCompanion(
            sessionID: session.id,
            mode: .standardPomodoro,
            pomodoroPhase: .init(phaseStartedAt: start, phaseEndsAt: start.addingTimeInterval(1_500))
        )
        XCTAssertEqual(
            FocusActivityLifecycle.step(for: session, companion: companion, now: start.addingTimeInterval(60)),
            .show(staleDate: nil)
        )
    }
}
