import Foundation

extension TaskCaptureParser {
    struct RecurrenceMatch {
        /// `.weekly([])` means "weekly on whichever day this is planned for".
        let pattern: TaskRepeatPattern
        let range: Range<String.Index>
    }

    /// A rule that says "every", wherever it stands.
    static func everyRecurrenceMatch(in text: String) -> RecurrenceMatch? {
        if let m = regexMatch(#"\bevery\s+week\s?day\b"#, in: text) {
            return RecurrenceMatch(pattern: .weekdays, range: m.range)
        }
        // "every N weeks" — 2 is biweekly; anything else has no representable
        // pattern here, so it is left unclaimed rather than rounded to weekly.
        if let m = regexMatch(#"\bevery\s+(\d{1,2})\s+weeks?\b"#, in: text),
           let value = Int(captured(m.groups, 1, in: text) ?? ""), value == 2 {
            return RecurrenceMatch(pattern: .biweekly(.allDays), range: m.range)
        }
        // "every monday" / "every mon"
        if let m = regexMatch(
            #"\bevery\s+(monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thurs|thu|friday|fri|saturday|sat|sunday|sun)\b"#,
            in: text
        ), let word = captured(m.groups, 1, in: text)?.lowercased(),
           let days = daysOfWeek(for: word) {
            return RecurrenceMatch(pattern: .weekly(days), range: m.range)
        }
        if let m = regexMatch(#"\bevery\s+day\b"#, in: text) {
            return RecurrenceMatch(pattern: .daily, range: m.range)
        }
        if let m = regexMatch(#"\bevery\s+week\b"#, in: text) {
            return RecurrenceMatch(pattern: .weekly([]), range: m.range)
        }
        return nil
    }

    /// "daily", "weekly" or "weekdays" as the last word of the text.
    ///
    /// Anywhere else the word describes the task: "weekly review notes" is one
    /// task. Words already claimed (a time, a tag) do not count, so
    /// "vitamins daily 9am" still ends in "daily".
    static func trailingRecurrenceMatch(in text: String, ignoring claimed: [Range<String.Index>]) -> RecurrenceMatch? {
        let word = #"(?<![\w-])(daily|weekly|weekdays)(?![\w-])"#
        guard let m = regexMatch(word + "(?!.*" + word + ")", in: text),
              let name = captured(m.groups, 1, in: text)?.lowercased() else { return nil }
        let rest = text[m.range.upperBound...].indices
            .filter { index in claimed.contains(where: { $0.contains(index) }) == false }
            .map { text[$0] }
        guard rest.allSatisfy({ $0.isWhitespace || $0 == "@" }) else { return nil }
        switch name {
        case "daily": return RecurrenceMatch(pattern: .daily, range: m.range)
        case "weekdays": return RecurrenceMatch(pattern: .weekdays, range: m.range)
        default: return RecurrenceMatch(pattern: .weekly([]), range: m.range)
        }
    }

    private static func daysOfWeek(for word: String) -> TaskRepeatPattern.DaysOfWeek? {
        switch word {
        case "sunday", "sun": return .sunday
        case "monday", "mon": return .monday
        case "tuesday", "tue", "tues": return .tuesday
        case "wednesday", "wed": return .wednesday
        case "thursday", "thu", "thurs": return .thursday
        case "friday", "fri": return .friday
        case "saturday", "sat": return .saturday
        default: return nil
        }
    }
}

extension ParsedCapture {
    /// The day a repeat starts when the text named no day of its own.
    func firstRepeatDay(now: Date, calendar: Calendar = .current) -> Date? {
        guard dueDate == nil else { return nil }
        return repeatPattern?.firstOccurrence(onOrAfter: now, calendar: calendar)
    }
}

extension TaskRepeatPattern.DaysOfWeek {
    init(dayOf date: Date, calendar: Calendar) {
        self.init(rawValue: 1 << (calendar.component(.weekday, from: date) - 1))
    }
}

extension TaskRepeatPattern {
    /// The repeat in a receipt, which already names the first day.
    var receiptName: String {
        switch self {
        case .weekly: String(localized: "Weekly")
        case .biweekly: String(localized: "Every 2 weeks")
        case .monthly: String(localized: "Monthly")
        case .yearly: String(localized: "Yearly")
        case .daily, .weekdays, .custom: displayName
        }
    }

    /// Fills in the weekday of a weekly rule that named none.
    func repeating(on day: Date, calendar: Calendar) -> TaskRepeatPattern {
        guard case .weekly(let days) = self, days.isEmpty else { return self }
        return .weekly(DaysOfWeek(dayOf: day, calendar: calendar))
    }

    /// `date`, or the next day this rule falls on, at the same time of day.
    func firstOccurrence(onOrAfter date: Date, calendar: Calendar) -> Date {
        let days: DaysOfWeek
        switch self {
        case .weekdays: days = .weekdays
        case .weekly(let named), .biweekly(let named): days = named
        case .daily, .monthly, .yearly, .custom: return date
        }
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            if days.contains(DaysOfWeek(dayOf: day, calendar: calendar)) { return day }
        }
        return date
    }
}
