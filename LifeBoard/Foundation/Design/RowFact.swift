import Foundation
import LifeBoardDomain
import LifeBoardUI

/// The one line of fact under a task's title: "2:00 PM · 25 min".
///
/// At most two facts, in a fixed order: when, how long, the deadline, and the
/// age of work from an earlier day when neither a time nor a deadline shows.
enum RowFact {
    static let separator = " · "

    static func text(for task: PlanningTaskSummary, now: Date = Date(), calendar: Calendar = .current) -> String? {
        text(
            start: task.scheduledStartAt,
            planned: task.metadata.planningDay?.startDate(calendar: calendar),
            due: task.dueDate,
            duration: task.estimatedDuration,
            now: now,
            calendar: calendar
        )
    }

    /// `planned` is a day; `start` is a day and time. A `due` at midnight is a
    /// day with no time. `nil` when there is nothing true to say.
    static func text(
        start: Date?,
        planned: Date?,
        due: Date?,
        duration: TimeInterval?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String? {
        // A task saved with only a due day is stored with a start at that same
        // midnight and `isAllDay` false. That start is a day, not a time.
        let isDayOnly = start != nil && start == due
            && start.map { TaskScheduleNormalizer.isDateOnly($0, calendar: calendar) } == true
        let planned = isDayOnly ? planned ?? start : planned
        let start = isDayOnly ? nil : start
        let when = whenText(start: start, planned: planned, now: now, calendar: calendar)
        let deadline = deadlineText(due: due, start: start, planned: planned, now: now, calendar: calendar)
        var facts = [when, durationText(duration), deadline].compactMap { $0 }
        if when == nil, deadline == nil {
            let age = [planned, start, due].compactMap { $0 }.lazy
                .compactMap { OverdueAgeFormatter.lateLabel(dueDate: $0, now: now, calendar: calendar) }
                .first
            if let age { facts.append(age) }
        }
        return facts.isEmpty ? nil : facts.prefix(2).joined(separator: separator)
    }

    private static func whenText(start: Date?, planned: Date?, now: Date, calendar: Calendar) -> String? {
        if let start, calendar.isDate(start, inSameDayAs: now) { return time(start, calendar: calendar) }
        guard let day = [start, planned].compactMap({ $0 }).first(where: { daysAhead($0, now: now, calendar: calendar) > 0 })
        else { return nil }
        return daysAhead(day, now: now, calendar: calendar) == 1
            ? String(localized: "Tomorrow")
            : weekdayOrDate(day, now: now, calendar: calendar)
    }

    private static func durationText(_ duration: TimeInterval?) -> String? {
        guard let duration, duration >= 30 else { return nil }
        return LifeBoardDuration.text(seconds: duration)
    }

    /// Only a deadline still ahead, and only when it adds to the planned time.
    private static func deadlineText(
        due: Date?, start: Date?, planned: Date?, now: Date, calendar: Calendar
    ) -> String? {
        guard let due else { return nil }
        let ahead = daysAhead(due, now: now, calendar: calendar)
        guard ahead >= 0 else { return nil }
        // Work from an earlier day is on today's list now.
        let plan = max(start ?? planned ?? now, calendar.startOfDay(for: now))
        let hasTime = due != calendar.startOfDay(for: due)
        if ahead == 0, hasTime {
            if let start, calendar.isDate(start, equalTo: due, toGranularity: .minute) { return nil }
            return String(localized: "due \(time(due, calendar: calendar))")
        }
        guard calendar.isDate(due, inSameDayAs: plan) == false else { return nil }
        switch ahead {
        case 0: return String(localized: "due today")
        case 1: return String(localized: "due tomorrow")
        default: return String(localized: "due \(weekdayOrDate(due, now: now, calendar: calendar))")
        }
    }

    private static func daysAhead(_ date: Date, now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
    }

    private static func time(_ date: Date, calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(
            date: .omitted, time: .shortened,
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ))
    }

    /// "Fri" inside a week, "Oct 3" beyond it.
    private static func weekdayOrDate(_ date: Date, now: Date, calendar: Calendar) -> String {
        let style = Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        )
        return daysAhead(date, now: now, calendar: calendar) < 7
            ? date.formatted(style.weekday(.abbreviated))
            : date.formatted(style.month(.abbreviated).day())
    }
}
