import Foundation

/// How long a session's Live Activity stays up. Pure, so each state is tested
/// without ActivityKit.
enum FocusActivityLifecycle {
    enum Step: Equatable {
        /// At `staleDate` the widget changes what it says with no app running.
        case show(staleDate: Date?)
        /// Nil leaves the moment to the system.
        case end(leavesAt: Date?)
    }

    /// "Done · 30 min" leaves this long after the session stopped.
    static let doneStay: TimeInterval = 15 * 60
    /// The system ends an activity after eight hours.
    static let systemLimit: TimeInterval = 8 * 60 * 60
    /// "Still focusing · open LifeBoard". `FocusLiveActivityWidget` reads it.
    static let stillFocusingPhase = "stillFocusing"

    static func step(for session: FocusSessionV2, companion: FocusSessionCompanion?, now: Date) -> Step {
        if session.state == .ended {
            return .end(leavesAt: (session.endedAt ?? now).addingTimeInterval(doneStay))
        }
        // Its time is used up: done on the Lock Screen, still open in the app.
        if session.isTimeUp(companion: companion) {
            return .end(leavesAt: (session.pausedAt ?? now).addingTimeInterval(doneStay))
        }
        if session.targetDuration <= 0 {
            let limit = session.startedAt.addingTimeInterval(systemLimit)
            if now >= limit { return .end(leavesAt: nil) }
            return .show(staleDate: session.state == .running ? limit : nil)
        }
        // A Pomodoro goes on after its phase, so it never goes stale.
        guard session.state == .running, companion?.pomodoroPhase == nil else { return .show(staleDate: nil) }
        let remaining = max(0, session.targetDuration - session.focusedDuration(at: now))
        return .show(staleDate: now.addingTimeInterval(remaining))
    }

    static func phase(for session: FocusSessionV2, companion: FocusSessionCompanion?, now: Date) -> String {
        if session.state == .running, session.targetDuration <= 0,
           now >= session.startedAt.addingTimeInterval(systemLimit) {
            return stillFocusingPhase
        }
        return session.activityPhase(companion: companion)
    }
}
