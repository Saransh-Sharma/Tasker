import Foundation

/// Smaller days after time away: for as many days as the person was gone, up
/// to a week, Start the day picks two tasks instead of three and habits lead
/// with their small version. "Full day" ends it at once.
struct EasingBack: Equatable, Sendable {
    /// Two days without the app is a weekend, not an absence.
    static let shortestAbsence = 3
    static let longestStay = 7
    static let picks = 2
    /// The last easing day, as seconds since the reference date; 0 for none.
    /// No dots: `@AppStorage` does not see outside writes to a dotted key.
    static let storageKey = "lifeboardHomeEasingBackUntilV1"

    /// Midnight at the start of the last day that is kept small.
    let lastDay: Date

    /// The day of the return counts as the first one.
    init?(daysAway: Int, returning now: Date, calendar: Calendar = .current) {
        guard daysAway >= Self.shortestAbsence else { return nil }
        let days = min(daysAway, Self.longestStay)
        guard let last = calendar.date(byAdding: .day, value: days - 1, to: calendar.startOfDay(for: now)) else { return nil }
        lastDay = last
    }

    /// `nil` when nothing is stored or its last day has gone by.
    init?(stored seconds: Double, now: Date, calendar: Calendar = .current) {
        guard seconds > 0 else { return nil }
        let last = Date(timeIntervalSinceReferenceDate: seconds)
        guard calendar.startOfDay(for: now) <= last else { return nil }
        lastDay = last
    }

    static func current(
        now: Date = Date(), defaults: UserDefaults = .standard, calendar: Calendar = .current
    ) -> EasingBack? {
        let seconds = defaults.double(forKey: storageKey)
        guard seconds > 0 else { return nil }
        let local = localEnd(defaults: defaults, calendar: calendar)
        return EasingBack(stored: local?.timeIntervalSinceReferenceDate ?? seconds, now: now, calendar: calendar)
    }

    private static let manualKey = "lifeboardManualEasingDayV1"

    private static func localEnd(defaults: UserDefaults, calendar: Calendar) -> Date? {
        guard let values = defaults.array(forKey: manualKey) as? [Int], values.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: values[0], month: values[1], day: values[2]))
    }

    private static func remember(_ day: Date, defaults: UserDefaults, calendar: Calendar) {
        let date = calendar.dateComponents([.year, .month, .day], from: day)
        guard let year = date.year, let month = date.month, let last = date.day else { return }
        defaults.set([year, month, last], forKey: manualKey)
    }

    static func choose(
        days: Int, now: Date = Date(), defaults: UserDefaults = .standard, calendar: Calendar = .current
    ) {
        guard [1, 3, 7].contains(days),
              let end = calendar.date(byAdding: .day, value: days - 1, to: calendar.startOfDay(for: now)) else { return }
        remember(end, defaults: defaults, calendar: calendar)
        defaults.set(end.timeIntervalSinceReferenceDate, forKey: storageKey)
    }

    func begin(defaults: UserDefaults = .standard, now: Date = Date(), calendar: Calendar = .current) {
        if let until = Self.localEnd(defaults: defaults, calendar: calendar),
           until >= calendar.startOfDay(for: now) { return }
        defaults.removeObject(forKey: Self.manualKey)
        defaults.set(lastDay.timeIntervalSinceReferenceDate, forKey: Self.storageKey)
    }

    static func end(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        // Ignore automatic suggestions through the end of the cancelled period.
        let seconds = defaults.double(forKey: storageKey)
        if seconds > 0, localEnd(defaults: defaults, calendar: calendar) == nil {
            remember(Date(timeIntervalSinceReferenceDate: seconds), defaults: defaults, calendar: calendar)
        }
        defaults.removeObject(forKey: storageKey)
    }

    /// How many tasks Start the day preselects: pass it as `limit`.
    static func startDayPicks(
        now: Date = Date(), defaults: UserDefaults = .standard, calendar: Calendar = .current
    ) -> Int {
        current(now: now, defaults: defaults, calendar: calendar) == nil ? DayOpenScenarioBuilder.proposalLimit : picks
    }

    /// "Easing back until Jan 4".
    func title(calendar: Calendar = .current) -> String {
        let style = Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ).month(.abbreviated).day()
        return String(localized: "Easing back until \(lastDay.formatted(style))")
    }
}
