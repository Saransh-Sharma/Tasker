import Foundation
import LifeBoardUI

/// The words on Make it fit.
enum FitCopy {
    /// "1h 20m over", or "Fits · done by 6:10 PM".
    static func headline(_ fit: SlippingDay.Measure, calendar: Calendar = .current) -> String {
        if let partial = partialHeadline(fit, format: compact) { return partial }
        guard fit.fits else { return String(localized: "\(compact(fit.over)) over") }
        guard fit.work > 0 else { return String(localized: "Fits") }
        return String(localized: "Fits · done by \(MoveDestination.time(fit.finishTime, calendar: calendar))")
    }

    static func spokenHeadline(_ fit: SlippingDay.Measure, calendar: Calendar = .current) -> String {
        if let partial = partialHeadline(fit, format: { LifeBoardDuration.text(seconds: $0) }) { return partial }
        return fit.fits
            ? headline(fit, calendar: calendar)
            : String(localized: "\(LifeBoardDuration.text(seconds: fit.over)) over")
    }

    /// A known excess is still useful when some work has no estimate.
    /// No finish time or success claim until every remaining task has a time.
    private static func partialHeadline(_ fit: SlippingDay.Measure, format: (TimeInterval) -> String) -> String? {
        guard fit.hasWorkingHours else { return String(localized: "No working hours set") }
        let missing = fit.missingEstimateCount
        guard missing > 0 else { return nil }
        let detail = missing == 1 ? String(localized: "1 task not estimated")
            : String(localized: "\(missing) tasks not estimated")
        if fit.over >= 60 { return String(localized: "At least \(format(fit.over)) over · \(detail)") }
        guard fit.work > 0 else { return detail }
        return String(localized: "\(format(fit.work)) estimated · \(detail)")
    }

    static func cost(on day: Date, over: TimeInterval, spoken: Bool = false) -> String {
        let weekday = day.formatted(.dateTime.weekday(.wide))
        let duration = spoken ? LifeBoardDuration.text(seconds: over) : compact(over)
        return String(localized: "\(weekday) · \(duration) over")
    }

    static func primary(moved: Int, startsFocus: Bool) -> String {
        if moved == 0, startsFocus { return String(localized: "Start focus") }
        return moved == 1 ? String(localized: "Move 1 task") : String(localized: "Move \(moved) tasks")
    }

    static let estimateChoices: [TimeInterval] = [15, 25, 45, 60].map { $0 * 60 }

    /// The estimate is what the sum is made of, so a missing one is asked for.
    static func estimate(_ task: PlanningTaskSummary) -> String {
        guard let estimate = FitDraft.estimate(task) else { return String(localized: "Set time") }
        return LifeBoardDuration.text(seconds: estimate)
    }

    /// "Tomorrow", or "Fri, Jan 8" for a picked day.
    static func destination(_ destination: MoveDestination, startsFocus: Bool, calendar: Calendar = .current) -> String {
        if startsFocus { return String(localized: "First 10 minutes") }
        guard case .day(let date) = destination else { return destination.title }
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// "Standup 10:00 AM".
    static func fixed(_ commitment: PlanningFixedCommitment, calendar: Calendar = .current) -> String {
        "\(commitment.title) \(MoveDestination.time(commitment.startAt, calendar: calendar))"
    }

    /// "1h 20m": short enough to stay on one line beside the bar.
    private static func compact(_ seconds: TimeInterval) -> String {
        Duration.seconds((seconds / 60).rounded() * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}
