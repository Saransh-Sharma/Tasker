import XCTest
@testable import LifeBoard

/// "+5 min" moves the planned end of a running session.
final class FocusExtendTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func testExtendAddsFiveMinutesOnce() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        let tap = FocusSessionCommand(sessionID: session.id, kind: .extend, occurredAt: start.addingTimeInterval(600))

        let extended = FocusSessionStateMachine.applying(tap, to: session)
        XCTAssertEqual(extended.targetDuration, 1_800)
        XCTAssertEqual(FocusSessionStateMachine.applying(tap, to: extended).targetDuration, 1_800, "The same tap counts once.")

        let next = FocusSessionCommand(sessionID: session.id, kind: .extend, occurredAt: start.addingTimeInterval(610))
        XCTAssertEqual(FocusSessionStateMachine.applying(next, to: extended).targetDuration, 2_100)
    }

    func testExtendMovesTheEndAlert() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        let now = start.addingTimeInterval(600)
        let extended = FocusSessionStateMachine.applying(
            .init(sessionID: session.id, kind: .extend, occurredAt: now), to: session
        )
        XCTAssertEqual(
            FocusEndAlertPolicy.decision(for: session, now: now, notificationsAuthorized: true),
            .schedule(after: 900)
        )
        XCTAssertEqual(
            FocusEndAlertPolicy.decision(for: extended, now: now, notificationsAuthorized: true),
            .schedule(after: 1_200)
        )
        XCTAssertEqual(FocusStartupRepairPolicy.plannedEnd(for: extended), start.addingTimeInterval(1_800))
    }

    func testOnlyARunningTimedSessionExtends() {
        func target(after kind: FocusSessionCommandKind?, of duration: TimeInterval, tapAt: TimeInterval) -> TimeInterval {
            var session = FocusSessionV2(targetDuration: duration, startedAt: start)
            if let kind {
                session = FocusSessionStateMachine.applying(
                    .init(sessionID: session.id, kind: kind, occurredAt: start.addingTimeInterval(60)), to: session
                )
            }
            return FocusSessionStateMachine.applying(
                .init(sessionID: session.id, kind: .extend, occurredAt: start.addingTimeInterval(tapAt)), to: session
            ).targetDuration
        }
        XCTAssertEqual(target(after: .pause, of: 1_500, tapAt: 120), 1_500)
        XCTAssertEqual(target(after: .end(.completed), of: 1_500, tapAt: 120), 1_500)
        XCTAssertEqual(target(after: nil, of: 0, tapAt: 120), 0, "A stopwatch has no end to move.")
        XCTAssertEqual(target(after: nil, of: 1_500, tapAt: 1_500), 1_500, "A spent session offers +10 min instead.")
    }

    func testPomodoroIsNotExtended() async throws {
        let fixture = FocusCommandsFixture()
        defer { fixture.removeFiles() }
        let now = Date()
        let started = try await fixture.commands.start(.init(
            mode: .pomodoro(focus: 1_500, breakDuration: 300, rounds: 2), startedAt: now
        ))
        let result = try await fixture.commands.extend(sessionID: started.session.id, at: now.addingTimeInterval(60))
        XCTAssertEqual(result.session.targetDuration, 1_500)
    }

    #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
    func testLiveActivityFollowsTheEndAndNeverEndsAStopwatch() {
        let now = start.addingTimeInterval(600)
        let timed = FocusLiveActivityCoordinator.contentState(
            for: FocusSessionV2(targetDuration: 1_800, startedAt: start), companion: nil, now: now
        )
        XCTAssertEqual(timed.expectedEndAt, start.addingTimeInterval(1_800))

        let untimed = FocusLiveActivityCoordinator.contentState(
            for: FocusSessionV2(targetDuration: 0, startedAt: start), companion: nil, now: now
        )
        XCTAssertNil(untimed.expectedEndAt)
        XCTAssertNil(untimed.targetDuration)
        XCTAssertEqual(untimed.phase, "running")
        XCTAssertEqual(untimed.focusedDuration, 600)
    }
    #endif
}
