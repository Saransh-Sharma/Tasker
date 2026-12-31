import Foundation

extension TaskCaptureParser {
    struct RecurrenceMatch {
        /// `.weekly([])` means "weekly on whichever day this is planned for", and
        /// so do `.biweekly([])` and a monthly rule with day 0.
        let pattern: TaskRepeatPattern
        let range: Range<String.Index>
        /// "Daily" in "daily until friday" is a repeat only because of its end.
        var needsEnd = false
    }

    private static let dayName = "(?:monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thurs|thu|friday|fri|saturday|sat|sunday|sun)"
    /// "mon and wed", "mon, wed & fri".
    private static let dayList = dayName + #"(?:(?:\s*,\s*(?:and\s+)?|\s+and\s+|\s*&\s*|\s+)"# + dayName + #")*\b"#
    private static let oneMonth = #"of\s+(?:the|every|each)\s+month\b"#

    /// A rule that says "every", wherever it stands. A rule the app cannot keep
    /// ("every 3 weeks", "every last weekday") is left unread, and `CaptureGap`
    /// says it is not set.
    static func everyRecurrenceMatch(in text: String) -> RecurrenceMatch? {
        fortnightlyMatch(in: text) ?? monthDayMatch(in: text) ?? simpleEveryMatch(in: text) ?? wordBeforeAnEnd(in: text)
    }

    /// "every other week", "every 2 weeks", "every other fri".
    private static func fortnightlyMatch(in text: String) -> RecurrenceMatch? {
        if let m = regexMatch(#"\bevery\s+(?:other|2|two)\s+weeks?\b"#, in: text) {
            return RecurrenceMatch(pattern: .biweekly([]), range: m.range)
        }
        guard let m = regexMatch(#"\bevery\s+other\s+("# + dayList + ")", in: text),
              let days = captured(m.groups, 1, in: text).map(daysOfWeek(in:)) else { return nil }
        return RecurrenceMatch(pattern: .biweekly(days), range: m.range)
    }

    /// "every 3rd friday", "last friday of every month", "every month on the 5th".
    private static func monthDayMatch(in text: String) -> RecurrenceMatch? {
        if let m = regexMatch(#"\bevery\s+month\s+(?:on\s+)?(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)\b"#, in: text),
           let day = captured(m.groups, 1, in: text).flatMap(Int.init), (1...31).contains(day) {
            return RecurrenceMatch(pattern: .monthly(.onDate(day)), range: m.range)
        }
        let digits = "1st|2nd|3rd|4th|last"
        // "Every second friday" alone usually means every other one, so the
        // spelled-out words need "of the month".
        let every = #"\bevery\s+("# + digits + #")\s+("# + dayName + #")\b(?:\s+"# + oneMonth + ")?"
        let ofMonth = #"\b(?:every\s+|on\s+the\s+|the\s+)?("# + digits + #"|first|second|third|fourth)\s+("# + dayName + #")\s+"# + oneMonth
        guard let m = regexMatch(ofMonth, in: text) ?? regexMatch(every, in: text),
              let place = captured(m.groups, 1, in: text)?.lowercased(),
              let name = captured(m.groups, 2, in: text)?.lowercased(),
              let weekday = weekdayIndex(for: name) else { return nil }
        let week: Int
        switch place {
        case "1st", "first": week = 1
        case "2nd", "second": week = 2
        case "3rd", "third": week = 3
        case "4th", "fourth": week = 4
        default: return RecurrenceMatch(pattern: .monthly(.lastWeekday(dayOfWeek: weekday)), range: m.range)
        }
        return RecurrenceMatch(pattern: .monthly(.onWeekday(weekOfMonth: week, dayOfWeek: weekday)), range: m.range)
    }

    private static func simpleEveryMatch(in text: String) -> RecurrenceMatch? {
        if let m = regexMatch(#"\bevery\s+week\s?day\b"#, in: text) {
            return RecurrenceMatch(pattern: .weekdays, range: m.range)
        }
        if let m = regexMatch(#"\bevery\s+"# + dayList, in: text) {
            return RecurrenceMatch(pattern: .weekly(daysOfWeek(in: String(text[m.range]))), range: m.range)
        }
        if let m = regexMatch(#"\bevery\s+(\d{1,2}|other|two|three)\s+days?\b"#, in: text),
           let word = captured(m.groups, 1, in: text)?.lowercased(),
           let count = ["other": 2, "two": 2, "three": 3][word] ?? Int(word), count > 0 {
            let pattern: TaskRepeatPattern = count == 1 ? .daily : .custom(.init(intervalDays: count))
            return RecurrenceMatch(pattern: pattern, range: m.range)
        }
        if let m = regexMatch(#"\bevery\s+day\b"#, in: text) {
            return RecurrenceMatch(pattern: .daily, range: m.range)
        }
        if let m = regexMatch(#"\bevery\s+week\b"#, in: text) {
            return RecurrenceMatch(pattern: .weekly([]), range: m.range)
        }
        if let m = regexMatch(#"\bevery\s+month\b"#, in: text) {
            return RecurrenceMatch(pattern: .monthly(.dayPlannedFor), range: m.range)
        }
        return nil
    }

    /// "daily until friday": the end after it is what makes the word a repeat.
    private static func wordBeforeAnEnd(in text: String) -> RecurrenceMatch? {
        guard let m = regexMatch(#"(?<![\w-])(daily|weekly|weekdays|monthly)(?=\s+"# + endWords + ")", in: text),
              let name = captured(m.groups, 1, in: text)?.lowercased() else { return nil }
        switch name {
        case "daily": return RecurrenceMatch(pattern: .daily, range: m.range, needsEnd: true)
        case "weekdays": return RecurrenceMatch(pattern: .weekdays, range: m.range, needsEnd: true)
        case "weekly": return RecurrenceMatch(pattern: .weekly([]), range: m.range, needsEnd: true)
        default: return RecurrenceMatch(pattern: .monthly(.dayPlannedFor), range: m.range, needsEnd: true)
        }
    }

    static let endWords = #"(?:until|till|ending(?:\s+on)?)\s+"#

    /// "until Aug 3" or "ending in 6 months", somewhere after the repeat.
    static func repeatEnd(
        in text: String,
        after repeats: Range<String.Index>,
        now: Date,
        calendar: Calendar
    ) -> (day: Date, range: Range<String.Index>)? {
        for word in allRegexMatches(#"(?<![\w-])"# + endWords, in: text) where word.range.lowerBound >= repeats.upperBound {
            guard let match = dateMatch(in: text, at: word.range.upperBound, now: now, calendar: calendar),
                  let date = resolveDueDate(date: match.phrase, time: nil, now: now, calendar: calendar).dueDate else { continue }
            // "Until Jan 5", typed in December, is next January.
            let isOver = calendar.startOfDay(for: date) < calendar.startOfDay(for: now)
            guard let day = isOver ? calendar.date(byAdding: .year, value: 1, to: date) : date else { continue }
            return (calendar.startOfDay(for: day), word.range.lowerBound..<match.range.upperBound)
        }
        return nil
    }

    /// "daily", "weekly" or "weekdays" as the last word of the text.
    ///
    /// Anywhere else the word describes the task: "weekly review notes" is one
    /// task. Words already claimed (a time, a tag) do not count, so
    /// "vitamins daily 9am" still ends in "daily".
    static func trailingRecurrenceMatch(in text: String) -> RecurrenceMatch? {
        let word = #"(?<![\w-])(daily|weekly|weekdays)(?![\w-])"#
        guard let m = regexMatch(word + #"(?=[\s@\x{FFFD}]*$)"#, in: text),
              let name = captured(m.groups, 1, in: text)?.lowercased() else { return nil }
        switch name {
        case "daily": return RecurrenceMatch(pattern: .daily, range: m.range)
        case "weekdays": return RecurrenceMatch(pattern: .weekdays, range: m.range)
        default: return RecurrenceMatch(pattern: .weekly([]), range: m.range)
        }
    }

    private static func daysOfWeek(in words: String) -> TaskRepeatPattern.DaysOfWeek {
        words.lowercased()
            .split(whereSeparator: { $0.isLetter == false })
            .reduce(into: []) { days, word in days.formUnion(daysOfWeek(for: String(word)) ?? []) }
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
        guard plannedDay == nil, deadline == nil else { return nil }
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

    /// The repeat on a chip: "Every 2 weeks on Wed", "Daily until 3 Aug".
    var captureName: String {
        guard case .custom(let rule) = self, let end = rule.endDate else { return displayName }
        return String(localized: "\(displayName) until \(end.formatted(.dateTime.day().month(.abbreviated)))")
    }

    /// Fills in the day of a rule that named none, from the day it is planned for.
    func repeating(on day: Date, calendar: Calendar) -> TaskRepeatPattern {
        switch self {
        case .weekly(let days) where days.isEmpty: .weekly(DaysOfWeek(dayOf: day, calendar: calendar))
        case .biweekly(let days) where days.isEmpty: .biweekly(DaysOfWeek(dayOf: day, calendar: calendar))
        case .monthly(.onDate(0)): .monthly(.onDate(calendar.component(.day, from: day)))
        default: self
        }
    }

    /// The same rule with a last day, or nil when it has nowhere to keep one:
    /// only `CustomPattern`, a count of days, stores an end.
    func ending(on day: Date) -> TaskRepeatPattern? {
        switch self {
        case .daily: .custom(.init(intervalDays: 1, endDate: day))
        case .custom(let rule):
            .custom(.init(intervalDays: rule.intervalDays, endDate: day, maxOccurrences: rule.maxOccurrences))
        case .weekdays, .weekly, .biweekly, .monthly, .yearly: nil
        }
    }

    /// `date`, or the next day this rule falls on, at the same time of day.
    func firstOccurrence(onOrAfter date: Date, calendar: Calendar) -> Date {
        nextNamedDay(onOrAfter: date, calendar: calendar) ?? date
    }

    /// The next day the rule names, or nil when it names none (or one that never
    /// comes). A fifth Friday is at most three months away.
    func nextNamedDay(onOrAfter date: Date, calendar: Calendar) -> Date? {
        switch self {
        case .daily, .yearly, .custom, .monthly(.onDate(0)): return nil
        case .weekdays, .weekly, .biweekly, .monthly: break
        }
        for offset in 0..<100 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            if names(day, calendar: calendar) { return day }
        }
        return nil
    }

    private func names(_ date: Date, calendar: Calendar) -> Bool {
        let day = calendar.component(.day, from: date)
        let weekday = calendar.component(.weekday, from: date)
        switch self {
        case .weekdays: return DaysOfWeek.weekdays.contains(DaysOfWeek(dayOf: date, calendar: calendar))
        case .weekly(let days), .biweekly(let days): return days.contains(DaysOfWeek(dayOf: date, calendar: calendar))
        case .monthly(.onDate(let named)): return day == named
        case .monthly(.onWeekday(let week, let named)): return weekday == named && (day - 1) / 7 + 1 == week
        case .monthly(.lastWeekday(let named)):
            let length = calendar.range(of: .day, in: .month, for: date)?.count ?? 31
            return weekday == named && day + 7 > length
        case .daily, .yearly, .custom: return false
        }
    }
}

private extension TaskRepeatPattern.MonthlyPattern {
    /// "Every month" before its day is known. Never saved: `repeating(on:)`
    /// replaces it.
    static let dayPlannedFor = Self.onDate(0)
}
