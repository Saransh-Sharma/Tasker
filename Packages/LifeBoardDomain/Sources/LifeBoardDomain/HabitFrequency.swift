import Foundation

/// How often a habit comes round, as one choice.
///
/// The store keeps it in two places: which days it is due (`HabitCadenceDraft`)
/// and a goal of so many days a week or month (`HabitTargetConfig`). Reading and
/// writing both here keeps them from disagreeing.
public enum HabitFrequency: Equatable, Hashable, Sendable {
    case everyDay
    /// Calendar weekdays, 1 = Sunday.
    case someDays(Set<Int>)
    case timesAWeek(Int)
    case timesAMonth(Int)
    case everyFewDays(Int)

    public static let weekdays: Set<Int> = [2, 3, 4, 5, 6]

    public init(cadence: HabitCadenceDraft, config: HabitTargetConfig) {
        if let goal = config.periodGoal {
            self = goal.period == .month ? .timesAMonth(goal.count) : .timesAWeek(goal.count)
            return
        }
        switch cadence {
        case .daily:
            self = .everyDay
        case .weekly(let days, _, _):
            self = .someDays(days.isEmpty ? Self.weekdays : Set(days))
        case .interval(let days, _, _):
            self = days > 1 ? .everyFewDays(days) : .everyDay
        }
    }

    /// Writes the choice into both places. The time of day, the day's amount
    /// and its small version stay as they are.
    ///
    /// "Every few days" counts from an anchor that is stored with the schedule
    /// and is not part of this value, so changing the gap never moves it.
    public func apply(to cadence: inout HabitCadenceDraft, config: inout HabitTargetConfig) {
        let time = cadence.time
        switch self {
        case .everyDay:
            config.clearPeriodGoal()
            cadence = .daily(hour: time.hour, minute: time.minute)
        case .someDays(let days):
            config.clearPeriodGoal()
            let chosen = days.filter { (1...7).contains($0) }
            cadence = .weekly(
                daysOfWeek: (chosen.isEmpty ? Self.weekdays : chosen).sorted(), hour: time.hour, minute: time.minute
            )
        case .everyFewDays(let days):
            config.clearPeriodGoal()
            cadence = .interval(days: max(2, days), hour: time.hour, minute: time.minute)
        case .timesAWeek(let count):
            Self.setGoal(count, .week, cadence: &cadence, config: &config)
        case .timesAMonth(let count):
            Self.setGoal(count, .month, cadence: &cadence, config: &config)
        }
    }

    /// Any day can count toward a new goal. Days an existing goal was already
    /// limited to are kept.
    private static func setGoal(
        _ count: Int, _ period: HabitQuotaPeriod, cadence: inout HabitCadenceDraft, config: inout HabitTargetConfig
    ) {
        if config.periodGoal == nil {
            cadence = .daily(hour: cadence.time.hour, minute: cadence.time.minute)
        }
        config.setPeriodGoal(count: count, period: period)
    }
}

public extension HabitCadenceDraft {
    var time: (hour: Int?, minute: Int?) {
        switch self {
        case .daily(let hour, let minute), .weekly(_, let hour, let minute), .interval(_, let hour, let minute):
            (hour, minute)
        }
    }

    /// The same days at another time of day.
    func at(hour: Int?, minute: Int?) -> HabitCadenceDraft {
        switch self {
        case .daily: .daily(hour: hour, minute: minute)
        case .weekly(let days, _, _): .weekly(daysOfWeek: days, hour: hour, minute: minute)
        case .interval(let days, _, _): .interval(days: days, hour: hour, minute: minute)
        }
    }
}
