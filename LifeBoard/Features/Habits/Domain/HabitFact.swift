import Foundation
import LifeBoardDomain

/// The one line of fact under a habit's name.
///
/// One fact, the first that is true: a cover used or a streak ended (once, see
/// `HabitEventGate`), a streak that can reconnect, the amount left today, the
/// week's or month's progress, then the streak. An amount that is reached stays
/// in the line, with the progress or streak after it.
enum HabitFact {
    /// - Parameters:
    ///   - event: what `HabitEventGate.take(from:)` returned for this open.
    ///   - reading: nil until it has loaded; the other facts still show.
    ///   - streak: the stored streak.
    static func line(
        event: HabitRunEvent? = nil,
        reading: HabitStreakReading? = nil,
        amount: HomeHabitCopy.Amount? = nil,
        period: HomeHabitCopy.PeriodProgress? = nil,
        streak: Int,
        isQuit: Bool = false
    ) -> String? {
        let offer = reading?.reconnectOffer.map(HabitStreakLines.reconnect)
        if let event, let reading, let text = eventText(event, reading: reading, offer: offer) { return text }
        if let offer { return offer }
        let progress = period?.text ?? HabitStreakLines.streak(streak, isQuit: isQuit)
        guard let amount else { return progress }
        let reading = HabitRingGeometry.accessibilityValue(
            value: amount.value, target: amount.target, unit: amount.unit, isTimed: amount.isTimed
        )
        guard amount.value >= amount.target, let progress else { return reading }
        return reading + RowFact.separator + progress
    }

    /// "Every day", "3 a week", "Mon Wed Fri": for a habit with nothing else to say.
    static func schedule(cadence: HabitCadenceDraft, config: HabitTargetConfig?) -> String {
        let frequency = HabitFrequency(cadence: cadence, config: config ?? HabitTargetConfig())
        guard case .someDays(let days) = frequency else { return frequency.text }
        return HabitBoardPresentationBuilder.cadenceLabel(for: .weekly(daysOfWeek: days.sorted()))
    }

    private static func eventText(_ event: HabitRunEvent, reading: HabitStreakReading, offer: String?) -> String? {
        switch event.kind {
        case .coverUsed:
            let covers = HabitStreakLines.coversLeft(reading.run.coversLeft)
            guard event.number != reading.today - 1 else { return String(localized: "Yesterday covered · \(covers)") }
            let day = HabitStreakLines.weekday(reading.date(of: event.number), calendar: reading.calendar)
            return String(localized: "\(day) covered · \(covers)")
        case .ended(let length):
            return offer.map { String(localized: "New streak · \($0)") } ?? HabitStreakLines.ended(at: length)
        case .reconnected, .coverEarned:
            return nil
        }
    }
}

/// Lets a covered or ended streak speak once per device.
struct HabitEventGate {
    static let key = "habit.streakEvent.lastShown"
    /// Older news stays in the sheet. It also keeps weekday names unambiguous.
    private static let freshDays = 6

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// The event to show on this open, and marks it shown. Call it once when a
    /// list loads and keep the result; calling it from `body` would lose it.
    func take(from reading: HabitStreakReading) -> HabitRunEvent? {
        guard let event = Self.news(in: reading) else { return nil }
        // At most one covered or ended event a day, so its day names it.
        var shown = defaults.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
        let habit = reading.habitID.uuidString
        if let last = shown[habit], last >= event.number { return nil }
        shown[habit] = event.number
        defaults.set(shown, forKey: Self.key)
        return event
    }

    /// The latest covered or ended event, unless the streak is back since. A
    /// slip on a quit habit was logged by hand and is not news.
    static func news(in reading: HabitStreakReading) -> HabitRunEvent? {
        guard reading.isQuit == false else { return nil }
        let latest = reading.run.events.last { event in
            if case .coverEarned = event.kind { return false }
            return true
        }
        guard let latest, latest.number >= reading.today - freshDays else { return nil }
        if case .reconnected = latest.kind { return nil }
        return latest
    }
}
