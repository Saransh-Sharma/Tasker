import Foundation
import LifeBoardDomain

/// When the evening begins, and which day it belongs to.
///
/// The evening starts at the person's own "Close the day" time and runs until
/// 3 AM, so closing at 1 AM closes the day that just ended.
struct RitualWindow: Equatable, Sendable {
    /// Until this hour the evening still belongs to the day before.
    static let dayTurnsAtHour = 3

    var closeHour: Int
    var closeMinute: Int

    init(closeHour: Int, closeMinute: Int = 0) {
        self.closeHour = closeHour
        self.closeMinute = closeMinute
    }

    init(preferences: NotificationPreferences) {
        self.init(closeHour: preferences.nightlyHour, closeMinute: preferences.nightlyMinute)
    }

    static var current: RitualWindow { RitualWindow(preferences: NotificationPreferencesStore.shared.load()) }

    func isEvening(_ now: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let opens = closeHour * 60 + closeMinute
        let turns = Self.dayTurnsAtHour * 60
        // Someone who closes at 12:30 AM has an evening inside the small hours.
        if opens < turns { return minute >= opens && minute < turns }
        return minute >= opens || minute < turns
    }

    /// The day a close opened at `date` is about.
    ///
    /// Exactly midnight is a day with no time, as a notification sends it, and
    /// is left alone. The answer is itself midnight, so asking twice is safe.
    static func day(for date: Date, calendar: Calendar = .current) -> Date {
        let midnight = calendar.startOfDay(for: date)
        guard date > midnight, calendar.component(.hour, from: date) < dayTurnsAtHour,
              let dayBefore = calendar.date(byAdding: .day, value: -1, to: midnight) else { return date }
        return dayBefore
    }

    /// "Close the day" for today. After midnight the day closed is the one
    /// before, so the title says which: "Close Tuesday", or "Close Dec 21" for
    /// a day more than a week back, whose weekday would be ambiguous.
    static func closeTitle(for day: Date, now: Date, calendar: Calendar = .current) -> String {
        guard calendar.isDate(day, inSameDayAs: now) == false else { return String(localized: "Close the day") }
        let from = calendar.startOfDay(for: day), to = calendar.startOfDay(for: now)
        let daysAgo = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        let style = Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        )
        let name = (1...6).contains(daysAgo)
            ? day.formatted(style.weekday(.wide))
            : day.formatted(style.month(.abbreviated).day())
        return String(localized: "Close \(name)")
    }

    /// When the day `date` belongs to is over: 3 AM of the next one.
    static func end(ofDayAt date: Date, calendar: Calendar = .current) -> Date? {
        let start = calendar.startOfDay(for: day(for: date, calendar: calendar))
        return calendar.date(byAdding: .day, value: 1, to: start)
            .flatMap { calendar.date(bySettingHour: dayTurnsAtHour, minute: 0, second: 0, of: $0) }
    }
}
