import Foundation
import LifeBoardDomain

/// The line under a habit's name in Habit settings.
enum HabitPolicyLine {
    /// "Paused until Jan 5 · Recovery on · Grade and streak". Parts with
    /// nothing to report are left out.
    static func text(
        _ policy: HabitResiliencePolicy, isPaused: Bool = false, now: Date = Date(), calendar: Calendar = .current
    ) -> String {
        var parts = [pause(policy, isPaused: isPaused, now: now, calendar: calendar)].compactMap { $0 }
        parts.append(policy.recoveryEnabled ? String(localized: "Recovery on") : String(localized: "Recovery off"))
        parts.append(
            policy.streakPresentation == .gradeAndStreak ? String(localized: "Grade and streak") : String(localized: "Counts only")
        )
        let offDays = policy.offDays.count
        if offDays > 0 {
            parts.append(offDays == 1 ? String(localized: "1 day off") : String(localized: "\(offDays) days off"))
        }
        return parts.joined(separator: RowFact.separator)
    }

    /// The pause today is in, else the next one planned. One that is over is
    /// not news.
    private static func pause(
        _ policy: HabitResiliencePolicy, isPaused: Bool, now: Date, calendar: Calendar
    ) -> String? {
        if let title = HabitPauseState(isPaused: isPaused, policy: policy, now: now, calendar: calendar).title(calendar: calendar) {
            return title
        }
        let next = policy.vacationRanges.compactMap { HabitCalendarDate($0.startDay).start(in: calendar) }.filter { $0 > now }.min()
        return next.map { String(localized: "Pause starts \(HabitPauseState.day($0, calendar: calendar))") }
    }
}
