import Foundation

/// Where a task goes. The words and symbols are `DecisionDestination`'s; this
/// adds the date a commit needs and the receipt it leaves.
enum MoveDestination: Hashable, Sendable {
    case today
    case laterToday(start: Date)
    case tomorrow
    case day(Date)
    case someday
    case letGo
    case alreadyDone

    var glossary: DecisionDestination {
        switch self {
        case .today: .today
        case .laterToday: .laterToday
        case .tomorrow: .tomorrow
        case .day: .pickDay
        case .someday: .someday
        case .letGo: .letGo
        case .alreadyDone: .alreadyDone
        }
    }

    var title: String { glossary.title }
    var systemImage: String { glossary.systemImage }

    /// A picked day that turns out to be today or tomorrow is called that.
    func resolved(now: Date, calendar: Calendar = .current) -> MoveDestination {
        guard case .day(let date) = self else { return self }
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) { return .tomorrow }
        return .day(calendar.startOfDay(for: date))
    }

    /// "Moved to Tomorrow" for one task, "3 tasks moved to Tomorrow" for more.
    func receiptText(count: Int = 1, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch resolved(now: now, calendar: calendar) {
        case .today:
            return count == 1 ? String(localized: "Planned for Today") : String(localized: "\(count) tasks planned for Today")
        case .laterToday(let start):
            // A timed move can land on another day; then the day is the news.
            return Self.moved(count, to: calendar.isDate(start, inSameDayAs: now)
                ? Self.time(start, calendar: calendar)
                : Self.shortDay(start, calendar: calendar))
        case .tomorrow:
            return Self.moved(count, to: DecisionDestination.tomorrow.title)
        case .day(let date):
            return Self.moved(count, to: count == 1
                ? Self.shortDay(date, calendar: calendar)
                : Self.nearDay(date, now: now, calendar: calendar))
        case .someday:
            return Self.moved(count, to: DecisionDestination.someday.title)
        case .letGo:
            return count == 1 ? String(localized: "Let go") : String(localized: "\(count) tasks let go")
        case .alreadyDone:
            return count == 1 ? String(localized: "Marked done") : String(localized: "\(count) tasks marked done")
        }
    }

    /// "4:30 PM", in the person's 12- or 24-hour setting.
    static func time(_ date: Date, calendar: Calendar = .current) -> String {
        date.formatted(style(Date.FormatStyle(date: .omitted, time: .shortened), calendar))
    }

    private static func moved(_ count: Int, to place: String) -> String {
        count == 1 ? String(localized: "Moved to \(place)") : String(localized: "\(count) tasks moved to \(place)")
    }

    /// "Fri, Jan 8".
    private static func shortDay(_ date: Date, calendar: Calendar) -> String {
        date.formatted(style(.dateTime.weekday(.abbreviated).month(.abbreviated).day(), calendar))
    }

    /// "Friday" while the weekday alone is unambiguous, else "Fri, Jan 8".
    private static func nearDay(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
        guard (1...6).contains(days) else { return shortDay(date, calendar: calendar) }
        return date.formatted(style(.dateTime.weekday(.wide), calendar))
    }

    private static func style(_ base: Date.FormatStyle, _ calendar: Calendar) -> Date.FormatStyle {
        var style = base
        style.timeZone = calendar.timeZone
        return style
    }
}
