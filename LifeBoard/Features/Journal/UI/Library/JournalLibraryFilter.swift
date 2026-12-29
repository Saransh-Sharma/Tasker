import Foundation
import LifeBoardDomain

/// Which days the Library shows by date.
enum JournalWhenFilter: Hashable {
    case anyTime
    case thisMonth
    case year(Int)
    /// Whole days, both ends included.
    case range(from: Date, to: Date)

    func contains(_ day: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        switch self {
        case .anyTime:
            return true
        case .thisMonth:
            return calendar.isDate(day, equalTo: now, toGranularity: .month)
        case .year(let year):
            return calendar.component(.year, from: day) == year
        case .range(let from, let to):
            let start = calendar.startOfDay(for: day)
            return start >= calendar.startOfDay(for: min(from, to)) && start <= calendar.startOfDay(for: max(from, to))
        }
    }

    /// The chosen value; `nil` when any time will do.
    var title: String? {
        switch self {
        case .anyTime: return nil
        case .thisMonth: return String(localized: "This month")
        case .year(let year): return String(year)
        case .range(let from, let to):
            let style = Date.FormatStyle(date: .abbreviated, time: .omitted)
            return "\(from.formatted(style)) – \(to.formatted(style))"
        }
    }
}

struct JournalMonthGroup: Identifiable, Equatable {
    /// The month's first day.
    let month: Date
    let days: [JournalDayValue]
    var id: Date { month }
}

struct JournalYearCount: Identifiable, Equatable {
    let year: Int
    let count: Int
    var id: Int { year }
}

/// The Library's shape, worked out from the days it was given. All pure.
enum JournalLibraryGroups {
    /// Newest month first, and newest day first inside it.
    static func months(_ days: [JournalDayValue], calendar: Calendar = .current) -> [JournalMonthGroup] {
        Dictionary(grouping: days) { monthStart($0.day, calendar) }
            .map { month, days in JournalMonthGroup(month: month, days: days.sorted { $0.day > $1.day }) }
            .sorted { $0.month > $1.month }
    }

    /// Every year with a day in it, newest first.
    static func years(_ days: [JournalDayValue], calendar: Calendar = .current) -> [JournalYearCount] {
        Dictionary(grouping: days) { calendar.component(.year, from: $0.day) }
            .map { JournalYearCount(year: $0.key, count: $0.value.count) }
            .sorted { $0.year > $1.year }
    }

    /// Days written in each month of a year, keyed by the month's first day.
    static func monthCounts(_ days: [JournalDayValue], year: Int, calendar: Calendar = .current) -> [Date: Int] {
        days.reduce(into: [:]) { counts, day in
            guard calendar.component(.year, from: day.day) == year else { return }
            counts[monthStart(day.day, calendar), default: 0] += 1
        }
    }

    static func months(of year: Int, calendar: Calendar = .current) -> [Date] {
        (1...12).compactMap { calendar.date(from: DateComponents(year: year, month: $0, day: 1)) }
    }

    private static func monthStart(_ date: Date, _ calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }
}
