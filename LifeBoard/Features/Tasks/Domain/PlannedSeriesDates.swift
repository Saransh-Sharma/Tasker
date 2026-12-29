import Foundation

/// When tasks without a deadline started to repeat on this device. Repeating
/// tasks saved before it are left as they were.
public enum PlannedSeriesEpoch {
    static let defaultsKey = "lifeboard.tasks.plannedSeries.epoch.v1"

    /// Written the first time it is asked for, and never again.
    public static func resolve(defaults: UserDefaults = .standard, now: Date = Date()) -> Date {
        if let stored = defaults.object(forKey: defaultsKey) as? Date { return stored }
        defaults.set(now, forKey: defaultsKey)
        return now
    }
}

/// The days a repeating task with no deadline still needs a copy for.
enum PlannedSeriesDates {
    private static let maximumSteps = 4_096

    private struct Rhythm: Hashable {
        let phase: Int?
        let hour: Int
        let minute: Int
    }

    /// - Parameter lastCopyCreatedAt: Every day up to `daysAhead` after this was
    ///   already filled. Comparing days with the copies instead would recreate
    ///   each one the person has moved.
    static func missing(
        pattern: TaskRepeatPattern,
        anchor: Date,
        lastCopyCreatedAt: Date?,
        daysAhead: Int,
        now: Date,
        calendar: Calendar
    ) -> [Date] {
        guard let horizon = calendar.date(byAdding: .day, value: max(daysAhead, 1), to: now) else { return [] }
        let filledThrough = lastCopyCreatedAt.flatMap {
            calendar.date(byAdding: .day, value: max(daysAhead, 1), to: $0)
        }
        let today = calendar.startOfDay(for: now)
        return dates(pattern, after: anchor, through: horizon, calendar: calendar).filter { date in
            guard date >= today else { return false }
            return filledThrough.map { date > $0 } ?? true
        }
    }

    /// The earliest task still on the series’ rhythm. Moving one task, even the
    /// first, must not shift every later one.
    static func anchor(pattern: TaskRepeatPattern, members: [Date], calendar: Calendar) -> Date? {
        let groups = Dictionary(grouping: members.sorted()) { date in
            Rhythm(
                phase: phase(pattern, date, calendar),
                hour: calendar.component(.hour, from: date),
                minute: calendar.component(.minute, from: date)
            )
        }
        return groups.values.max { left, right in
            left.count == right.count ? left[0] > right[0] : left.count < right.count
        }?.first
    }

    /// Whether the rule needs a first day to count from, as "every 2 weeks" does.
    static func countsFromADay(_ pattern: TaskRepeatPattern) -> Bool {
        phase(pattern, Date(), .current) != nil
    }

    private static func phase(_ pattern: TaskRepeatPattern, _ date: Date, _ calendar: Calendar) -> Int? {
        let origin = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        func dayNumber(_ day: Date) -> Int {
            calendar.dateComponents([.day], from: origin, to: calendar.startOfDay(for: day)).day ?? 0
        }
        switch pattern {
        case .weekly(let days):
            return days.isEmpty || days == .allDays ? dayNumber(date) % 7 : nil
        case .biweekly(let days):
            if days.isEmpty || days == .allDays { return dayNumber(date) % 14 }
            return dayNumber(calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date) % 14
        case .custom(let rule):
            return dayNumber(date) % max(rule.intervalDays, 1)
        case .daily, .weekdays, .monthly, .yearly:
            return nil
        }
    }

    /// Every day the rule falls on after `anchor`, up to `horizon` and up to its
    /// own last day.
    static func dates(
        _ pattern: TaskRepeatPattern,
        after anchor: Date,
        through horizon: Date,
        calendar: Calendar
    ) -> [Date] {
        switch pattern {
        case .weekly(let days):
            return steps(.weekly(named(days, anchor, calendar)), after: anchor, through: horizon)
        case .biweekly(let days):
            // `nextOccurrence` never skips a week, so the odd weeks go here.
            guard let firstWeek = calendar.dateInterval(of: .weekOfYear, for: anchor)?.start else { return [] }
            return steps(.weekly(named(days, anchor, calendar)), after: anchor, through: horizon).filter { date in
                guard let week = calendar.dateInterval(of: .weekOfYear, for: date)?.start,
                      let days = calendar.dateComponents([.day], from: firstWeek, to: week).day else { return false }
                return days % 14 == 0
            }
        case .monthly(.onWeekday), .monthly(.lastWeekday):
            // `nextOccurrence` has no answer for "the 3rd Friday".
            return steps(after: anchor, through: horizon) { cursor in
                calendar.date(byAdding: .day, value: 1, to: cursor)
                    .flatMap { pattern.nextNamedDay(onOrAfter: $0, calendar: calendar) }
            }
        case .custom(let rule):
            let dates = steps(pattern, after: anchor, through: horizon)
            guard let end = rule.endDate else { return dates }
            return dates.filter { calendar.startOfDay(for: $0) <= calendar.startOfDay(for: end) }
        case .daily, .weekdays, .monthly, .yearly:
            return steps(pattern, after: anchor, through: horizon)
        }
    }

    /// "Weekly" with no day picked is stored as all seven. It means once a
    /// week, on the day the first task is planned for.
    private static func named(
        _ days: TaskRepeatPattern.DaysOfWeek,
        _ anchor: Date,
        _ calendar: Calendar
    ) -> TaskRepeatPattern.DaysOfWeek {
        days.isEmpty || days == .allDays ? .init(dayOf: anchor, calendar: calendar) : days
    }

    private static func steps(_ pattern: TaskRepeatPattern, after anchor: Date, through horizon: Date) -> [Date] {
        steps(after: anchor, through: horizon) { pattern.nextOccurrence(after: $0) }
    }

    private static func steps(after anchor: Date, through horizon: Date, next: (Date) -> Date?) -> [Date] {
        var dates: [Date] = []
        var cursor = anchor
        while dates.count < maximumSteps,
              let date = next(cursor),
              date > cursor, date <= horizon {
            dates.append(date)
            cursor = date
        }
        return dates
    }
}
