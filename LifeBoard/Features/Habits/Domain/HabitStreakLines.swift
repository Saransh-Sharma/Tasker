import Foundation
import LifeBoardDomain

/// The words for a streak, its days and its events, in one place and tested.
enum HabitStreakLines {
    /// Ten days of marks.
    struct MarkRow: Equatable, Identifiable {
        let id: Int
        /// "Dec 10".
        let label: String
        let marks: [HabitRunDayMark]
        /// "Dec 10 to 19: 6 done, 2 covered, 2 not logged".
        let spoken: String
    }

    struct EventLine: Equatable, Identifiable {
        /// The day number. Only one ending or reconnection happens a day.
        let id: Int
        let date: String
        let text: String
    }

    static let shownDays = 30
    static let daysPerRow = 10

    // MARK: Numbers

    /// "12-day streak", or "Clean 12 days" on a quit habit. Nil at zero.
    static func streak(_ days: Int, isQuit: Bool) -> String? {
        guard days > 0 else { return nil }
        return isQuit ? HomeHabitCopy.cleanCount(days) : HomeHabitCopy.streakAccessibility(days)
    }

    static func coversLeft(_ count: Int) -> String {
        count == 1 ? String(localized: "1 cover left") : String(localized: "\(count) covers left")
    }

    /// Habit detail: "12-day streak · best 39 · 1 cover left". `run` is nil
    /// until it has loaded.
    static func headline(streak days: Int, best: Int, isQuit: Bool, run: HabitRun?) -> String {
        var parts = [streak(days, isQuit: isQuit) ?? noStreak(best: best)]
        if best > days { parts.append(String(localized: "best \(best)")) }
        if let run, run.usesCover { parts.append(coversLeft(run.coversLeft)) }
        return parts.joined(separator: RowFact.separator)
    }

    /// The sheet: "22-day streak · 2 covers left".
    static func summary(_ reading: HabitStreakReading) -> String {
        let run = reading.run
        let length = streak(run.current, isQuit: reading.isQuit) ?? noStreak(best: run.best)
        return run.usesCover ? length + RowFact.separator + coversLeft(run.coversLeft) : length
    }

    private static func noStreak(best: Int) -> String {
        best > 0 ? String(localized: "No streak now") : String(localized: "No streak yet")
    }

    // MARK: The rule

    /// Quit habits and weekly or monthly goals have no covers and never
    /// reconnect, so they get their own lines.
    static func rules(isQuit: Bool, goalPeriod: HabitQuotaPeriod?) -> [String] {
        if goalPeriod == .month {
            return [String(localized: "Done and small days count."), String(localized: "Only a month below its goal ends a streak.")]
        }
        if goalPeriod != nil {
            return [String(localized: "Done and small days count."), String(localized: "Only a week below its goal ends a streak.")]
        }
        if isQuit {
            return [String(localized: "Clean days count. Days off are skipped."), String(localized: "A slip starts a new streak.")]
        }
        return [
            String(localized: "Done and small days count. Days off are skipped."),
            String(localized: "2 covers fill gaps. 7 days shown up earn one back."),
            String(localized: "Back within 7 days, 2 in a row, reconnects a streak."),
        ]
    }

    // MARK: Days

    static func markRows(_ reading: HabitStreakReading) -> [MarkRow] {
        let marks = reading.run.marks(last: shownDays, endingOn: reading.today)
        return stride(from: 0, to: marks.count, by: daysPerRow).map { start in
            let days = Array(marks[start..<min(start + daysPerRow, marks.count)])
            let first = days[0].number
            return MarkRow(
                id: first,
                label: day(reading.date(of: first), calendar: reading.calendar),
                marks: days,
                spoken: String(localized: "\(span(days, reading: reading)): \(counts(days.map(\.mark)))")
            )
        }
    }

    /// Only the marks these days hold.
    static func legend(_ reading: HabitStreakReading) -> [HabitDayMarkKind] {
        HabitDayMarkKind.legend(for: reading.run.marks(last: shownDays, endingOn: reading.today).map(\.mark))
    }

    /// "6 done, 2 covered, 2 not logged".
    static func counts(_ marks: [HabitDayMarkKind]) -> String {
        let parts = HabitDayMarkKind.allCases.compactMap { mark -> String? in
            let count = marks.filter { $0 == mark }.count
            guard count > 0 else { return nil }
            return switch mark {
            case .done: String(localized: "\(count) done")
            case .small: String(localized: "\(count) small")
            case .covered: String(localized: "\(count) covered")
            case .dayOff: String(localized: "\(count) off")
            case .openToday: String(localized: "today open")
            case .notLogged: String(localized: "\(count) not logged")
            case .future, .notStarted: nil
            }
        }
        return parts.isEmpty ? String(localized: "not started") : parts.joined(separator: ", ")
    }

    /// "Dec 10 to 19", or "Nov 30 to Dec 9" across months.
    private static func span(_ days: [HabitRunDayMark], reading: HabitStreakReading) -> String {
        let calendar = reading.calendar
        let start = reading.date(of: days[0].number)
        let end = reading.date(of: days[days.count - 1].number)
        let from = day(start, calendar: calendar)
        // Where the day comes first ("10 Dec"), a bare "19" would not read.
        let endsWithDay = from.hasSuffix("\(calendar.component(.day, from: start))")
        let to = endsWithDay && calendar.isDate(start, equalTo: end, toGranularity: .month)
            ? "\(calendar.component(.day, from: end))"
            : day(end, calendar: calendar)
        return String(localized: "\(from) to \(to)")
    }

    // MARK: Events

    /// Endings and reconnections in the days shown, oldest first. Covers are
    /// already visible as marks.
    static func eventLines(_ reading: HabitStreakReading) -> [EventLine] {
        reading.run.events.filter { $0.number > reading.today - shownDays }.compactMap { event in
            let text: String
            switch event.kind {
            case .ended(let length): text = ended(at: length)
            case .reconnected(let length): text = String(localized: "Reconnected at \(length)")
            case .coverUsed, .coverEarned: return nil
            }
            return EventLine(id: event.number, date: day(reading.date(of: event.number), calendar: reading.calendar), text: text)
        }
    }

    static func ended(at length: Int) -> String { String(localized: "Streak ended at \(length)") }

    /// "2 days in a row reconnects 12".
    static func reconnect(_ offer: HabitReconnectOffer) -> String {
        offer.daysNeeded == 1
            ? String(localized: "1 more day reconnects \(offer.previousStreak)")
            : String(localized: "\(offer.daysNeeded) days in a row reconnects \(offer.previousStreak)")
    }

    private static func day(_ date: Date, calendar: Calendar) -> String {
        date.formatted(style(calendar).month(.abbreviated).day())
    }

    static func weekday(_ date: Date, calendar: Calendar) -> String {
        date.formatted(style(calendar).weekday(.abbreviated))
    }

    private static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone)
    }
}
