import Foundation
import LifeBoardDomain

/// How long a pause lasts.
enum HabitPauseLength: Equatable, Sendable {
    case week
    /// The first day the habit is back.
    case until(Date)
    case untilResumed

    /// The day the habit is back. Nil when only the person ends the pause.
    func resumeDate(from now: Date, calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .week: return calendar.date(byAdding: .day, value: 7, to: today)
        case .until(let date): return calendar.startOfDay(for: date)
        case .untilResumed: return nil
        }
    }

    /// The days the pause takes, today first. They are stored as a vacation,
    /// which every streak, grade and reminder already understands. Nil when
    /// there is no resume date after today.
    func vacation(from now: Date, calendar: Calendar = .current) -> HabitVacationRange? {
        let today = calendar.startOfDay(for: now)
        guard let resume = resumeDate(from: now, calendar: calendar), resume > today,
              let last = calendar.date(byAdding: .day, value: -1, to: resume) else { return nil }
        return HabitVacationRange(
            startDay: PlanningDay(date: today, timeZone: calendar.timeZone, calendar: calendar),
            endDay: PlanningDay(date: last, timeZone: calendar.timeZone, calendar: calendar),
            label: String(localized: "Paused")
        )
    }
}

/// Whether a habit asks for anything today.
enum HabitPauseState: Equatable, Sendable {
    case active
    /// Comes back by itself on this day.
    case until(Date)
    case untilResumed

    init(isPaused: Bool, policy: HabitResiliencePolicy?, now: Date = Date(), calendar: Calendar = .current) {
        if isPaused {
            self = .untilResumed
        } else if let resume = policy?.resumeDate(after: now, calendar: calendar) {
            self = .until(resume)
        } else {
            self = .active
        }
    }

    /// "Paused until Jan 5". Nil when active.
    func title(calendar: Calendar = .current) -> String? {
        switch self {
        case .active: nil
        case .until(let date): String(localized: "Paused until \(Self.day(date, calendar: calendar))")
        case .untilResumed: String(localized: "Paused")
        }
    }

    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        date.formatted(Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ).month(.abbreviated).day())
    }
}

extension HabitResiliencePolicy {
    /// The first day after the vacation `now` falls in. Nil outside one.
    func resumeDate(after now: Date, calendar: Calendar = .current) -> Date? {
        var day = calendar.startOfDay(for: now)
        guard isOnVacation(day, calendar: calendar) else { return nil }
        // Vacations can touch or overlap, so walk to the first free day.
        for _ in 0..<Self.longestVacation {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            day = next
            if isOnVacation(day, calendar: calendar) == false { return day }
        }
        return nil
    }

    /// Ends the vacation `now` falls in. The days already taken stay off.
    mutating func endVacation(on now: Date, calendar: Calendar = .current) {
        let today = PlanningDay(date: now, timeZone: calendar.timeZone, calendar: calendar)
        guard let before = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) else { return }
        let yesterday = PlanningDay(date: before, timeZone: calendar.timeZone, calendar: calendar)
        vacationRanges = vacationRanges.compactMap { range in
            guard range.covers(today) else { return range }
            guard range.covers(yesterday) else { return nil }
            var shortened = range
            shortened.endDay = yesterday
            return shortened
        }
    }

    private func isOnVacation(_ date: Date, calendar: Calendar) -> Bool {
        let day = PlanningDay(date: date, timeZone: calendar.timeZone, calendar: calendar)
        return vacationRanges.contains { $0.covers(day) }
    }

    /// Ten years, so a damaged range cannot hold the app.
    private static var longestVacation: Int { 3_660 }
}

private extension HabitVacationRange {
    /// By date alone, as `HabitResiliencePolicy.isDayOff` compares.
    func covers(_ day: PlanningDay) -> Bool {
        let date = (day.year, day.month, day.day)
        return (startDay.year, startDay.month, startDay.day) <= date && date <= (endDay.year, endDay.month, endDay.day)
    }
}
