import Foundation
import LifeBoardDomain

/// One month of a habit's calendar.
struct HabitMonthPage: Identifiable, Equatable {
    struct Day: Identifiable, Equatable {
        let number: Int
        let date: Date
        /// Nil for days that are still to come or were not read.
        let cell: HabitDetailCalendarCellViewState?

        var id: Int { number }
        var mark: HabitDayMarkKind { cell?.mark ?? .future }
    }

    /// The month's first day.
    let month: Date
    let title: String
    /// Weekday letters in the person's own order.
    let weekdays: [String]
    /// Empty places before the 1st.
    let leadingBlanks: Int
    let days: [Day]

    var id: Date { month }
    var marks: [HabitDayMarkKind] { days.map(\.mark) }

    /// Every month that was read whole, and today's, oldest first.
    static func pages(from cells: [HabitDetailCalendarCellViewState], calendar: Calendar) -> [HabitMonthPage] {
        guard let first = cells.first?.cell.date,
              let today = cells.last(where: { $0.mark != .future })?.cell.date,
              var month = calendar.dateInterval(of: .month, for: first)?.start else { return [] }
        let byDate = Dictionary(cells.map { ($0.cell.date, $0) }) { first, _ in first }
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let weekdays = (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
        var pages: [HabitMonthPage] = []
        while month <= today, let next = calendar.date(byAdding: .month, value: 1, to: month) {
            // The weeks shown can start inside a month nobody asked for.
            if month >= first || next > today {
                pages.append(page(month, before: next, days: byDate, weekdays: weekdays, calendar: calendar))
            }
            month = next
        }
        return pages
    }

    private static func page(
        _ month: Date, before next: Date, days: [Date: HabitDetailCalendarCellViewState],
        weekdays: [String], calendar: Calendar
    ) -> HabitMonthPage {
        let count = calendar.dateComponents([.day], from: month, to: next).day ?? 0
        let style = Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        )
        return HabitMonthPage(
            month: month,
            title: month.formatted(style.month(.wide).year()),
            weekdays: weekdays,
            leadingBlanks: (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7,
            days: (0..<count).compactMap { offset in
                calendar.date(byAdding: .day, value: offset, to: month).map { date in
                    Day(number: offset + 1, date: date, cell: days[calendar.startOfDay(for: date)])
                }
            }
        )
    }
}

extension [HabitMonthPage] {
    /// The page to show: the chosen month, else the latest.
    func showing(_ month: Date?) -> HabitMonthPage? {
        first { $0.month == month } ?? last
    }

    /// The month `offset` pages from the one shown. Nil past either end.
    func month(_ offset: Int, from month: Date?) -> Date? {
        guard let shown = showing(month), let index = firstIndex(where: { $0.month == shown.month }),
              indices.contains(index + offset) else { return nil }
        return self[index + offset].month
    }
}

/// Days shown up this month, and by the same day last month.
struct HabitMonthComparison: Equatable {
    let count: Int
    /// Nil when the habit was not there for all of that time.
    let previous: Int?
    /// The day last month was counted to.
    let previousDay: Date?

    init?(_ months: [HabitMonthPage]) {
        guard let month = months.last else { return nil }
        count = month.marks.filter(\.isShownUp).count
        let elapsed = month.days.filter { $0.mark != .future }.count
        let earlier = Array(months.dropLast().last?.days.prefix(Swift.max(1, elapsed)) ?? [])
        // A month with days before the habit is not a fair number to stand beside.
        let isWhole = earlier.isEmpty == false && earlier.allSatisfy { $0.cell != nil && $0.mark != .notStarted }
        previous = isWhole ? earlier.filter { $0.mark.isShownUp }.count : nil
        previousDay = isWhole ? earlier.last?.date : nil
    }

    /// "18 days · 15 by Nov 29".
    func text(calendar: Calendar = .current) -> String {
        let days = count == 1 ? String(localized: "1 day") : String(localized: "\(count) days")
        guard let previous, let previousDay else { return days }
        let date = HabitPauseState.day(previousDay, calendar: calendar)
        return [days, String(localized: "\(previous) by \(date)")].joined(separator: RowFact.separator)
    }
}
