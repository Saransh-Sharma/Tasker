import Foundation
import LifeBoardDomain
import LifeBoardUI

/// The words on the card, label first.
extension BriefingContent {
    /// - Parameter naming: how a title is written; the voice passes its own.
    func cardWords(calendar: Calendar, naming: (BriefingName) -> String = { $0.title }) -> [String] {
        switch self {
        case .nothingPlanned:
            [String(localized: "Nothing planned")]
        case .day(let date, let facts):
            [Self.day(date, calendar: calendar)] + facts
        case .first(let item):
            [String(localized: "First")] + Self.item(item, calendar: calendar, naming: naming)
        case .then(let item):
            [String(localized: "Then")] + Self.item(item, calendar: calendar, naming: naming)
        case .next(let item, let minutesAway):
            [String(localized: "Next")] + Self.item(item, calendar: calendar, naming: naming)
                + Self.list(minutesAway.map { String(localized: "in \($0) min") })
        case .now(let name, let fact):
            [String(localized: "Now"), naming(name)] + Self.list(fact.map { Self.nowFact($0, calendar: calendar) })
        case .fromEarlier(let count):
            [String(localized: "From earlier"), "\(count)"]
        case .tally(let counts):
            counts
        case .focus(let duration):
            [String(localized: "Focus"), duration]
        case .focusDone(let duration):
            [String(localized: "Focus done"), duration]
        case .moved(let count, let target):
            Self.moved(count, to: target)
        case .tomorrow(let start):
            [String(localized: "Tomorrow"), String(localized: "first at \(Self.time(start, calendar: calendar))")]
        case .doses(let count, let date):
            [count == 1
                ? String(localized: "1 dose at \(Self.time(date, calendar: calendar))")
                : String(localized: "\(count) doses at \(Self.time(date, calendar: calendar))")]
        case .freeUntil(let date):
            [String(localized: "Free until \(Self.time(date, calendar: calendar))")]
        case .allDone(let count):
            [String(localized: "All done"), String(localized: "\(count) of \(count) today")]
        case .away(let days):
            [String(localized: "Away \(days) days")]
        case .waiting(let count, let oldestDays):
            [String(localized: "\(count) from earlier")] + Self.list(oldestDays.map { Self.oldest($0) })
        case .today(let facts):
            [String(localized: "Today")] + facts
        case .habitsToday, .habitsKept, .habitWeek, .reconnect:
            habitWords(naming: naming)
        }
    }

    private func habitWords(naming: (BriefingName) -> String) -> [String] {
        switch self {
        case .habitsToday(let count, let best):
            [String(localized: "Habits"), String(localized: "\(count) today")]
                + Self.list(best.map { String(localized: "\(naming($0.name)) on \($0.days)") })
        case .habitsKept(let tally):
            [String(localized: "Habits"), String(localized: "\(tally.kept) of \(tally.due)")]
        case .habitWeek(let habits):
            [String(localized: "Habits")] + habits.map { Self.week(of: $0, name: naming($0.name)) }
        case .reconnect(let name, let offer):
            [naming(name), HabitStreakLines.reconnect(offer)]
        default:
            []
        }
    }

    private static func item(
        _ item: BriefingItem, calendar: Calendar, naming: (BriefingName) -> String
    ) -> [String] {
        [naming(item.name)] + list(item.startAt.map { time($0, calendar: calendar) })
    }

    private static func list(_ fact: String?) -> [String] { fact.map { [$0] } ?? [] }

    /// "Read 5 of 7", or "Read 3 days" without a number to reach.
    private static func week(of habit: HabitWeek, name: String) -> String {
        if let goal = habit.goal { return String(localized: "\(name) \(habit.daysDone) of \(goal)") }
        return habit.daysDone == 1
            ? String(localized: "\(name) 1 day")
            : String(localized: "\(name) \(habit.daysDone) days")
    }

    private static func nowFact(_ fact: NowFact, calendar: Calendar) -> String {
        switch fact {
        case .minutes(let minutes): LifeBoardDuration.text(minutes: minutes)
        case .minutesLeft(let minutes): String(localized: "\(minutes) min left")
        case .paused: String(localized: "Paused")
        case .until(let date): String(localized: "Until \(time(date, calendar: calendar))")
        }
    }

    private static func moved(_ count: Int, to target: MoveTarget) -> [String] {
        switch target {
        case .tomorrow: [String(localized: "Moved"), String(localized: "\(count) to Tomorrow")]
        case .nextWeek: [String(localized: "Moved to next week"), "\(count)"]
        case .several: [String(localized: "Moved"), "\(count)"]
        }
    }

    private static func oldest(_ days: Int) -> String {
        days == 1 ? String(localized: "oldest 1 day") : String(localized: "oldest \(days) days")
    }

    /// "Tue, Dec 30".
    private static func day(_ date: Date, calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ).weekday(.abbreviated).month(.abbreviated).day())
    }

    private static func time(_ date: Date, calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(
            date: .omitted, time: .shortened,
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ))
    }
}
