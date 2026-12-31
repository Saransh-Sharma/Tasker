import XCTest
@testable import LifeBoard

/// A countdown stops at its planned end and is stored as paused. It must read
/// as done; a pause someone chose must not.
final class FocusEndedStateTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    private func paused(target: TimeInterval, after elapsed: TimeInterval, startedAt: Date? = nil) -> FocusSessionV2 {
        let startedAt = startedAt ?? start
        let session = FocusSessionV2(targetDuration: target, startedAt: startedAt)
        return FocusSessionStateMachine.applying(
            .init(sessionID: session.id, kind: .pause, occurredAt: startedAt.addingTimeInterval(elapsed)),
            to: session
        )
    }

    private func companion(_ mode: FocusMode, phase: FocusPomodoroPhase? = nil) -> FocusSessionCompanion {
        FocusSessionCompanion(sessionID: UUID(), mode: mode, pomodoroPhase: phase)
    }

    /// Two rounds of 25 + 5 minutes: 60 minutes in all.
    private var pomodoro: FocusSessionCompanion {
        companion(
            .pomodoro(focus: 1_500, breakDuration: 300, rounds: 2),
            phase: FocusPomodoroPhase(phaseStartedAt: start, phaseEndsAt: start.addingTimeInterval(1_500))
        )
    }

    func testSpentSessionIsDoneNotPaused() {
        var session = FocusSessionV2(targetDuration: 1_800, startedAt: start, accumulatedPauseDuration: 600)
        session = FocusSessionStateMachine.applying(
            .init(sessionID: session.id, kind: .pause, occurredAt: FocusStartupRepairPolicy.plannedEnd(for: session)),
            to: session
        )

        XCTAssertEqual(session.state, .paused)
        XCTAssertTrue(session.isTimeUp)
        XCTAssertTrue(session.isTimeUp(companion: companion(.countdown(duration: 1_800))))
        XCTAssertTrue(session.canAddTime(companion: companion(.countdown(duration: 1_800))))
        XCTAssertEqual(session.focusedTimeText, "30 min")
        XCTAssertEqual(session.activityPhase(companion: companion(.countdown(duration: 1_800))), "ended")
    }

    func testEarlyPauseIsStillPaused() {
        let session = paused(target: 1_800, after: 600)
        XCTAssertFalse(session.isTimeUp)
        XCTAssertEqual(session.activityPhase(companion: companion(.countdown(duration: 1_800))), "paused")
    }

    func testStopwatchIsNeverTimeUp() {
        let session = paused(target: 0, after: 7_200)
        XCTAssertFalse(session.isTimeUp)
        XCTAssertFalse(session.isTimeUp(companion: companion(.stopwatch)))
        XCTAssertFalse(session.isTimeUp(companion: companion(.openEnded)))
    }

    func testRunningSessionIsNotTimeUp() {
        XCTAssertFalse(FocusSessionV2(targetDuration: 1_800, startedAt: start).isTimeUp)
    }

    /// The target is one phase, so a later round is always past it.
    func testPausedPomodoroIsNotTimeUp() {
        let session = paused(target: 1_500, after: 2_400)
        XCTAssertFalse(session.isTimeUp(companion: pomodoro))
        XCTAssertEqual(session.activityPhase(companion: pomodoro), "paused")
    }

    func testPomodoroIsNotPausedBetweenPhases() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        for minutes in [25, 27, 30, 55, 59] {
            XCTAssertNil(FocusStartupRepairPolicy.commandKind(
                for: session, companion: pomodoro, now: start.addingTimeInterval(Double(minutes) * 60)
            ), "\(minutes) min")
        }
    }

    func testPomodoroIsPausedAfterItsLastPhase() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        let end = start.addingTimeInterval(3_600)
        XCTAssertEqual(
            FocusStartupRepairPolicy.commandKind(for: session, companion: pomodoro, now: end.addingTimeInterval(900)),
            .pause
        )
        XCTAssertEqual(FocusStartupRepairPolicy.plannedEnd(for: session, companion: pomodoro), end)

        let stopped = paused(target: 1_500, after: 3_600)
        XCTAssertTrue(stopped.isTimeUp(companion: pomodoro))
        XCTAssertFalse(stopped.canAddTime(companion: pomodoro), "No phase is left to resume into.")
    }

    func testReachingTheEndIsNotAnInterruption() {
        XCTAssertEqual(paused(target: 1_800, after: 1_800).interruptionCount, 0)
    }

    func testAManualPauseStillCounts() {
        XCTAssertEqual(paused(target: 1_800, after: 600).interruptionCount, 1)
        XCTAssertEqual(paused(target: 0, after: 600).interruptionCount, 1)
        // A Pomodoro's later rounds are past its target and can be interrupted.
        XCTAssertEqual(paused(target: 1_500, after: 2_400).interruptionCount, 1)
    }

    func testHomeShowsASpentSessionAsDone() {
        let session = paused(target: 1_800, after: 1_800)
        let hero = HomeLifeOSProjectionStore.spentFocusHero(
            for: session, companion: nil, taskTitle: "Write spec", now: start
        )
        XCTAssertEqual(hero.title, "Focus done · 30 min")
        XCTAssertEqual(hero.detail, "Write spec")
        XCTAssertEqual(hero.primaryActionTitle, "Open focus")
    }

    /// Real start times carry fractions, and adding then subtracting the
    /// target can land just short of it. Both the state and Resume must agree.
    func testDateRoundingAtThePlannedEndStillCountsAsSpent() {
        for step in 0..<200 {
            let startedAt = Date(timeIntervalSinceReferenceDate: 812_345_678 + Double(step) * 0.123_456_7)
            var session = paused(target: 1_800, after: 1_800, startedAt: startedAt)
            XCTAssertTrue(session.isTimeUp)
            session.addTimeIfSpent()
            XCTAssertEqual(session.targetDuration, 1_800 + FocusSessionV2.extraTime, accuracy: 0.001)
        }
    }

    func testContextDropsPausedOnceTheTimeIsUp() {
        let companion = FocusSessionCompanion(sessionID: UUID(), mode: .countdown(duration: 1_800))
        XCTAssertEqual(
            FocusSurfaceCommitmentSection.context(session: paused(target: 1_800, after: 1_800), companion: companion),
            "Countdown"
        )
        XCTAssertEqual(
            FocusSurfaceCommitmentSection.context(session: paused(target: 1_800, after: 600), companion: companion),
            "Countdown · paused"
        )
    }
}
