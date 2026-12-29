import Foundation
import LifeBoardDomain

/// A goal of so many days a week or month. Which days is up to the person, so
/// a quiet day is never a miss; only a finished period can fall short.
/// Weeks come from the calendar passed in: use `Calendar.habitWeek`.
public struct HabitPeriodGoal: Equatable, Sendable {
    public let count: Int
    public let period: HabitQuotaPeriod

    /// Nil for daily habits and daily amounts.
    public init?(_ config: HabitTargetConfig?) {
        guard case let .quota(count, period) = config?.effectiveTarget, period != .day, count > 0 else { return nil }
        self.count = count
        self.period = period
    }

    var component: Calendar.Component { period == .month ? .month : .weekOfYear }

    /// Days shown up in the period `date` falls in.
    func daysDone(in marks: [HabitDayMark], on date: Date, calendar: Calendar) -> Int {
        guard let interval = calendar.dateInterval(of: component, for: date) else { return 0 }
        return Set(marks.filter { $0.state == .success && interval.contains($0.date) && $0.date < interval.end }
            .map { calendar.startOfDay(for: $0.date) }).count
    }

    /// "2 of 3 this week".
    func progressText(done: Int) -> String {
        period == .month
            ? String(localized: "\(done) of \(count) this month")
            : String(localized: "\(done) of \(count) this week")
    }

    /// The days that count against a finished period: as many as it fell short
    /// by, latest first. Everything else quiet is just quiet.
    func shortfallDays(in marks: [HabitDayMark], now: Date, calendar: Calendar) -> Set<Date> {
        let byPeriod = Dictionary(grouping: marks) { calendar.dateInterval(of: component, for: $0.date)?.start ?? $0.date }
        var short: Set<Date> = []
        for (start, days) in byPeriod {
            guard let interval = calendar.dateInterval(of: component, for: start), interval.end <= now else { continue }
            let missing = count - days.filter { $0.state == .success }.count
            guard missing > 0 else { continue }
            let quiet = days.filter { $0.state == .none || $0.state == .failure }.map(\.date).sorted()
            short.formUnion(quiet.suffix(missing))
        }
        return short
    }
}
