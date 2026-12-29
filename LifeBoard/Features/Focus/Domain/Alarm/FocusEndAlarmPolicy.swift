import Foundation

/// What to do with a session's alarm when the session changes.
enum FocusEndAlarmStep: Equatable, Sendable {
    case ring(at: Date)
    /// The end has come, so the alarm may be ringing right now.
    case leave
    case cancel
}

extension FocusEndAlertPolicy {
    /// A Pomodoro ends itself at its last phase while Focus is open. An ending
    /// this close behind that moment must not silence its own alarm.
    static let selfEndingWindow: TimeInterval = 5

    /// `nil` when no alarm was asked for.
    static func alarmStep(
        for session: FocusSessionV2,
        companion: FocusSessionCompanion?,
        isChosen: Bool,
        now: Date
    ) -> FocusEndAlarmStep? {
        guard isChosen else { return nil }
        // An untimed session has no end to ring at.
        guard session.targetDuration > 0 else { return .cancel }
        switch session.state {
        case .running:
            let end = FocusStartupRepairPolicy.plannedEnd(for: session, companion: companion)
            return end > now ? .ring(at: end) : .leave
        case .paused:
            // Reaching the end is stored as a pause.
            return session.isTimeUp(companion: companion) ? .leave : .cancel
        case .ended:
            guard let endedAt = session.endedAt,
                  let lastPhaseEnd = FocusPomodoroNotificationPlan.lastPhaseEnd(for: companion) else { return .cancel }
            let late = endedAt.timeIntervalSince(lastPhaseEnd)
            return late >= -0.5 && late < selfEndingWindow ? .leave : .cancel
        case .idle:
            return .cancel
        }
    }

    /// The alarm replaces the alert at the very end; breaks are still announced.
    static func phaseAlerts(
        _ alerts: [FocusPomodoroNotificationPlan.Alert],
        alarmIsSet: Bool
    ) -> [FocusPomodoroNotificationPlan.Alert] {
        alarmIsSet ? Array(alerts.dropLast()) : alerts
    }
}
