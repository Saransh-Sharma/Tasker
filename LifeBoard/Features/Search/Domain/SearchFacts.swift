import Foundation
import LifeBoardDomain

/// The one fact beside each result. Pure, so each can be tested with a date.
enum SearchFacts {
    /// "Tomorrow 3:00 PM", "3 days old", "Done Dec 12", or the project.
    static func task(_ task: TaskDefinition, now: Date = Date(), calendar: Calendar = .current) -> String? {
        if task.isComplete {
            return task.dateCompleted.map { String(localized: "Done \(date($0, now: now, calendar: calendar))") }
                ?? String(localized: "Done")
        }
        let moments = [task.scheduledStartAt, task.dueDate].compactMap { $0 }
        let today = calendar.startOfDay(for: now)
        if let next = moments.first(where: { $0 >= today }) {
            let dayName = day(next, now: now, calendar: calendar)
            guard task.isAllDay == false, TaskScheduleNormalizer.isDateOnly(next, calendar: calendar) == false else {
                return dayName
            }
            return "\(dayName) \(next.formatted(style(calendar).hour().minute()))"
        }
        return moments.first.flatMap { OverdueAgeFormatter.lateLabel(dueDate: $0, now: now, calendar: calendar) }
            ?? task.projectName
    }

    static func habit(_ habit: HabitLibraryRow) -> String {
        if habit.isPaused { return String(localized: "Paused") }
        return HabitStreakLines.streak(habit.currentStreak, isQuit: habit.kind == .negative) ?? habit.lifeAreaName
    }

    static func note(editedAt: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        String(localized: "Edited \(date(editedAt, now: now, calendar: calendar))")
    }

    static func project(openTasks: Int?) -> String? {
        switch openTasks {
        case nil: nil
        case 0: String(localized: "No tasks")
        case 1: String(localized: "1 task")
        case let count?: String(localized: "\(count) tasks")
        }
    }

    static func moment(daysAway: Int?) -> String {
        switch daysAway {
        case nil: String(localized: "Past")
        case 0: String(localized: "Today")
        case 1: String(localized: "1 day")
        case let days?: String(localized: "\(days) days")
        }
    }

    static func entries(_ count: Int) -> String {
        count == 1 ? String(localized: "1 entry") : String(localized: "\(count) entries")
    }

    /// "Dec 12", with the year when it is not this one.
    static func date(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let monthAndDay = style(calendar).month(.abbreviated).day()
        return calendar.isDate(date, equalTo: now, toGranularity: .year)
            ? date.formatted(monthAndDay)
            : date.formatted(monthAndDay.year())
    }

    /// A day from today on: "Today", "Tomorrow", "Fri", "Dec 12".
    private static func day(_ moment: Date, now: Date, calendar: Calendar) -> String {
        let ahead = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: moment)
        ).day ?? 0
        switch ahead {
        case 0: return String(localized: "Today")
        case 1: return String(localized: "Tomorrow")
        case 2..<7: return moment.formatted(style(calendar).weekday(.abbreviated))
        default: return date(moment, now: now, calendar: calendar)
        }
    }

    private static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        )
    }
}
