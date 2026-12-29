import Foundation

extension PlanningDay {
    /// The same date, whichever time zone each was named in.
    func isSameDay(as other: PlanningDay) -> Bool {
        (year, month, day) == (other.year, other.month, other.day)
    }
}

/// How the week reads: from today on, with the days behind it folded.
enum PlanWeekLayout {
    /// Days before today fold only while today is on screen. A past week
    /// someone chose to look at shows all of its days.
    static func split(
        _ days: [PlanWeekDaySummary],
        today: PlanningDay
    ) -> (earlier: [PlanWeekDaySummary], shown: [PlanWeekDaySummary]) {
        guard let index = days.firstIndex(where: { $0.day.isSameDay(as: today) }) else { return ([], days) }
        return (Array(days[..<index]), Array(days[index...]))
    }

    /// "Dec 27 – Jan 2".
    static func rangeTitle(_ days: [PlanningDay], calendar: Calendar = .current) -> String? {
        guard let start = days.first?.startDate(calendar: calendar),
              let end = days.last?.startDate(calendar: calendar), start < end else { return nil }
        var style = Date.IntervalFormatStyle.interval.month(.abbreviated).day()
        style.locale = calendar.locale ?? .autoupdatingCurrent
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return (start..<end).formatted(style)
    }

    /// Timed work in clock order, then the rest as it came.
    static func ordered(
        _ tasks: [PlanningTaskSummary],
        on day: PlanningDay,
        calendar: Calendar = .current
    ) -> [PlanningTaskSummary] {
        let timed = tasks.compactMap { task in time(of: task, on: day, calendar: calendar).map { (task, $0) } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
        let timedIDs = Set(timed.map(\.id))
        return timed + tasks.filter { timedIDs.contains($0.id) == false }
    }

    /// The clock time a task has on this day. A start left over from another
    /// day is not one, nor is the midnight a day-only due date is stored with.
    static func time(of task: PlanningTaskSummary, on day: PlanningDay, calendar: Calendar = .current) -> Date? {
        guard let start = task.scheduledStartAt, let date = day.startDate(calendar: calendar),
              calendar.isDate(start, inSameDayAs: date) else { return nil }
        let isDayOnly = start == task.dueDate && start == calendar.startOfDay(for: start)
        return isDayOnly ? nil : start
    }
}
