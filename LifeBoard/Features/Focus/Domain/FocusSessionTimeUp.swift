import Foundation
import LifeBoardDomain
import LifeBoardUI

/// A session that stopped because its planned time ran out.
///
/// The end of a countdown is stored as a pause, so the person can still finish
/// or add time. These derive the difference between that and a pause someone
/// chose; nothing new is stored.
extension FocusSessionV2 {
    /// Paused with all of its planned time used.
    ///
    /// Knows only the session. Surfaces that also hold the companion ask
    /// `isTimeUp(companion:)`, because a Pomodoro's target is a single phase.
    var isTimeUp: Bool { state == .paused && isTargetSpent }

    /// A Pomodoro is done only once it stopped at or after its last phase.
    func isTimeUp(companion: FocusSessionCompanion?) -> Bool {
        guard isTimeUp, let pausedAt else { return false }
        guard let lastPhaseEnd = FocusPomodoroNotificationPlan.lastPhaseEnd(for: companion) else { return true }
        return pausedAt.addingTimeInterval(0.5) >= lastPhaseEnd
    }

    /// A finished Pomodoro has no phase left to resume into, so it can only
    /// be finished.
    func canAddTime(companion: FocusSessionCompanion?) -> Bool {
        isTimeUp(companion: companion) && companion?.pomodoroPhase == nil
    }

    /// Whether the stopped clock reached the target.
    ///
    /// The half second absorbs date rounding: a pause stamped at the planned
    /// end can read a fraction of a microsecond short of it.
    var isTargetSpent: Bool {
        pausedAt != nil && targetDuration > 0 && focusedDuration() + 0.5 >= targetDuration
    }

    /// Stopped exactly where it was planned to, which nobody interrupted.
    var isStoppedAtPlannedEnd: Bool {
        isTargetSpent && abs(focusedDuration() - targetDuration) <= 0.5
    }

    /// The Live Activity phase: a spent session shows as ended, not paused.
    func activityPhase(companion: FocusSessionCompanion?) -> String {
        (isTimeUp(companion: companion) ? FocusSessionState.ended : state).rawValue
    }

    /// "30 min"
    var focusedTimeText: String { LifeBoardDuration.text(seconds: focusedDuration()) }

    /// "Focus done · 30 min"
    var timeUpSummary: String { String(localized: "Focus done · \(focusedTimeText)") }

    /// "+10 min", the length Resume adds to a spent session.
    static var moreTimeTitle: String {
        String(localized: "+\(LifeBoardDuration.text(seconds: extraTime))")
    }
}
