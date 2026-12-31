import XCTest
import UserNotifications
@testable import LifeBoard

/// A Pomodoro's target is its first focus phase, so the generic end alert used
/// to fire beside the "Break" alert.
final class FocusPomodoroAlertTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    private func companion(_ mode: FocusMode, session: FocusSessionV2) -> FocusSessionCompanion {
        var phase: FocusPomodoroPhase?
        if case let .pomodoro(focus, _, _) = mode {
            phase = FocusPomodoroPhase(phaseStartedAt: start, phaseEndsAt: start.addingTimeInterval(focus))
        }
        return FocusSessionCompanion(sessionID: session.id, mode: mode, pomodoroPhase: phase)
    }

    func testPomodoroHasNoGenericEndAlert() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        let now = start.addingTimeInterval(300)
        let alerts = FocusPomodoroNotificationPlan.alerts(for: companion(.standardPomodoro, session: session), now: now)

        XCTAssertEqual(alerts.first?.fireDate, start.addingTimeInterval(1_500))
        XCTAssertEqual(
            FocusEndAlertPolicy.decision(for: session, now: now, notificationsAuthorized: true, phaseAlerts: alerts),
            .cancel
        )
    }

    func testPhaseNotificationsAreGroupedAndDoNotCollideWhenBreakIsZero() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        let mode = FocusMode.pomodoro(focus: 1_500, breakDuration: 0, rounds: 2)
        let alerts = FocusPomodoroNotificationPlan.alerts(for: companion(mode, session: session), now: start)
        XCTAssertEqual(alerts.map(\.fireDate), [start.addingTimeInterval(1_500), start.addingTimeInterval(3_000)])
        let notifications = FocusNotificationFallbackCoordinator.notifications(
            for: session, title: "Draft", now: start, authorized: true, phaseAlerts: alerts, alarmIsSet: false
        )
        XCTAssertEqual(notifications.count, 2)
        for request in notifications.map(\.request) {
            XCTAssertEqual(request.content.threadIdentifier, "lifeboard.focus.\(session.id.uuidString)")
            XCTAssertEqual(NotificationSubjectLink.url(from: request.content.userInfo)?.absoluteString,
                           "lifeboard://focus/\(session.id.uuidString)")
            XCTAssertTrue(request.content.categoryIdentifier.isEmpty)
        }
        let denied = FocusNotificationFallbackCoordinator.notifications(
            for: session, title: "Draft", now: start, authorized: false, phaseAlerts: alerts, alarmIsSet: false
        )
        XCTAssertTrue(denied.isEmpty)
    }

    func testCountdownKeepsItsEndAlert() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        let now = start.addingTimeInterval(300)
        let alerts = FocusPomodoroNotificationPlan.alerts(
            for: companion(.countdown(duration: 1_500), session: session),
            now: now
        )

        XCTAssertTrue(alerts.isEmpty)
        XCTAssertEqual(
            FocusEndAlertPolicy.decision(for: session, now: now, notificationsAuthorized: true, phaseAlerts: alerts),
            .schedule(after: 1_200)
        )
    }

    /// With no phase left to announce, the end alert is the only one there is.
    func testPomodoroPastItsLastPhaseKeepsTheEndAlert() {
        let now = start.addingTimeInterval(10_000)
        let session = FocusSessionV2(targetDuration: 10_600, startedAt: start)
        let alerts = FocusPomodoroNotificationPlan.alerts(for: companion(.standardPomodoro, session: session), now: now)

        XCTAssertTrue(alerts.isEmpty)
        XCTAssertEqual(
            FocusEndAlertPolicy.decision(for: session, now: now, notificationsAuthorized: true, phaseAlerts: alerts),
            .schedule(after: 600)
        )
    }
}
