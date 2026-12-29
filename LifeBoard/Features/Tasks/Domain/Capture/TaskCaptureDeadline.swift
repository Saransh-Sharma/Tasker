import Foundation

// MARK: - Words that are not read

extension TaskCaptureParser {
    /// Stands in for quoted words: a character no pattern matches.
    static let quoteMark = "\u{FFFC}"
    /// Stands in for words another pass has claimed.
    static let claimedMark = "\u{FFFD}"

    /// The text with every range replaced, one mark for each UTF-16 unit, so
    /// ranges found in the result fit the original.
    static func masking(_ ranges: [NSRange], in text: String, with mark: String) -> String {
        guard ranges.isEmpty == false else { return text }
        let result = NSMutableString(string: text)
        for range in ranges {
            result.replaceCharacters(in: range, with: String(repeating: mark, count: range.length))
        }
        return result as String
    }

    /// "Quoted words" stay words: no date, repeat, tag or reminder in them is read.
    static func hidingQuotes(in text: String) -> String {
        let quotes = allRegexMatches(#"(?<!\w)(?:"[^"\n]+"|\x{201C}[^\x{201D}\n]+\x{201D})(?!\w)"#, in: text)
        return masking(quotes.map { NSRange($0.range, in: text) }, in: text, with: quoteMark)
    }
}

// MARK: - Dates in a fixed place

extension TaskCaptureParser {
    /// "tod" and "tom" before a time or at the end of the text (words already
    /// claimed do not count).
    ///
    /// Both are also names. With a capital they are one: "Call Tom" has no date.
    /// A capital that opens the text says nothing, so there a time decides:
    /// "Tom 3pm call bank" is tomorrow, "Tom call bank" is Tom.
    static func shortDayMatch(in text: String, now: Date, calendar: Calendar) -> DateMatch? {
        let time = #"\s+(?:at\s+|from\s+|@\s*)?(?:\d{1,2}(?::\d{2})?\s*(?:am|pm|p)\b|\d{1,2}:\d{2}\b"#
            + #"|\d{1,2}(?::\d{2})?\s*[-\x{2013}]\s*\d|noon\b|midday\b|midnight\b)|\s+at\s+\d{1,2}\b"#
        let pattern = #"(?<![\w-])(?<!\bby\s)(tod|tom)\b(?=[\s.!\x{FFFD}]*$|("# + time + "))"
        for match in allRegexMatches(pattern, in: text) {
            guard let word = captured(match.groups, 1, in: text) else { continue }
            let opensText = text[..<match.range.lowerBound].allSatisfy(\.isWhitespace)
            let hasTime = captured(match.groups, 2, in: text) != nil
            guard word.first?.isLowercase == true || (opensText && hasTime) else { continue }
            let offset = word.lowercased() == "tom" ? 1 : 0
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { continue }
            return DateMatch(phrase: .day(day), range: match.range)
        }
        return nil
    }

    /// The date phrase that begins exactly at `start`, the longest that fits.
    static func dateMatch(in text: String, at start: String.Index, now: Date, calendar: Calendar) -> DateMatch? {
        let rest = String(text[start...])
        func placed(_ match: DateMatch, in source: String) -> DateMatch? {
            var range = NSRange(match.range, in: source)
            range.location += text[..<start].utf16.count
            return Range(range, in: text).map { DateMatch(phrase: match.phrase, range: $0) }
        }
        let ends = rest.split(whereSeparator: \.isWhitespace).prefix(5).map(\.endIndex)
        for end in ends.reversed() {
            let candidate = String(rest[..<end])
            guard let match = firstDateMatch(in: candidate, now: now, calendar: calendar),
                  match.range.lowerBound == candidate.startIndex else { continue }
            return placed(match, in: candidate)
        }
        // "Written by Tom" names a person; "by tom" is tomorrow.
        guard rest.first?.isLowercase == true,
              let match = shortDayMatch(in: rest, now: now, calendar: calendar),
              match.range.lowerBound == rest.startIndex else { return nil }
        return placed(match, in: rest)
    }

    /// The time that comes next after `start`, with only spaces between.
    private static func timeMatch(in text: String, after start: String.Index) -> TimeMatch? {
        let rest = String(text[start...])
        let ends = rest.split(whereSeparator: \.isWhitespace).prefix(3).map(\.endIndex)
        guard let end = ends.last else { return nil }
        let candidate = String(rest[..<end])
        guard timeRangeMatch(in: candidate) == nil,
              let match = firstTimeMatch(in: candidate),
              candidate[..<match.range.lowerBound].allSatisfy(\.isWhitespace) else { return nil }
        var range = NSRange(match.range, in: candidate)
        range.location += text[..<start].utf16.count
        return Range(range, in: text).map { TimeMatch(hour: match.hour, minute: match.minute, range: $0) }
    }
}

// MARK: - Deadlines

extension TaskCaptureParser {
    struct DeadlineMatch {
        let date: DatePhrase?
        let time: (hour: Int, minute: Int)?
        let range: Range<String.Index>
    }

    /// "by Friday", "due Friday", "due by Friday 5pm", "by 5pm", "tomorrow by 5pm".
    ///
    /// The one rule for what a deadline is. A date without "by" or "due" in
    /// front of it is the day to do the task.
    /// - Parameter readsTimeAlone: False beside a repeat: "every friday by 5pm"
    ///   is a time on each Friday.
    static func deadlineMatch(in text: String, readsTimeAlone: Bool, now: Date, calendar: Calendar) -> DeadlineMatch? {
        let words = allRegexMatches(#"(?<![\w-])(?:due(?:\s+(?:by|on|at))?|by)\s+(?:the\s+)?"#, in: text)
        for word in words {
            let start = word.range.upperBound
            if let date = dateMatch(in: text, at: start, now: now, calendar: calendar) {
                let time = date.isInstant ? nil : timeMatch(in: text, after: date.range.upperBound)
                return DeadlineMatch(
                    date: date.phrase,
                    time: time.map { (hour: $0.hour, minute: $0.minute) },
                    range: word.range.lowerBound..<(time?.range.upperBound ?? date.range.upperBound)
                )
            }
            guard readsTimeAlone, let time = timeMatch(in: text, after: start) else { continue }
            let clock = (hour: time.hour, minute: time.minute)
            guard let day = firstDateMatch(in: text, now: now, calendar: calendar) else {
                return DeadlineMatch(date: nil, time: clock, range: word.range.lowerBound..<time.range.upperBound)
            }
            // "Tomorrow by 5pm" is one phrase. A day elsewhere is a plan, and
            // the time belongs to it.
            guard day.isInstant == false, day.range.upperBound <= word.range.lowerBound,
                  text[day.range.upperBound..<word.range.lowerBound].allSatisfy(\.isWhitespace) else { continue }
            return DeadlineMatch(date: day.phrase, time: clock, range: day.range.lowerBound..<time.range.upperBound)
        }
        return nil
    }
}

extension InterpretationChip {
    /// "Due Fri", then the reminder: the chips that follow the planned day.
    static func deadlineAndReminder(
        _ parsed: ParsedCapture,
        deadline deadlineTexts: [String],
        reminder reminderTexts: [String],
        _ now: Date,
        _ calendar: Calendar
    ) -> [InterpretationChip] {
        var chips: [InterpretationChip] = []
        if let label = parsed.deadlineLabel(now: now, calendar: calendar) {
            chips.append(.init(label: label, systemImage: "calendar.badge.exclamationmark", sourceTexts: deadlineTexts))
        }
        if let reminder = parsed.reminderDate(now: now, calendar: calendar) {
            chips.append(.reminder(reminder, reminderTexts, now, calendar))
        }
        return chips
    }

    static func deadlineLabel(_ deadline: Date, isAllDay: Bool, now: Date, calendar: Calendar) -> String {
        String(localized: "Due \(whenLabel(deadline, isAllDay: isAllDay, now: now, calendar: calendar))")
    }
}

extension ParsedCapture {
    /// "Due Fri", or "Due Fri 5:00 PM" when a time was named with it.
    func deadlineLabel(now: Date = Date(), calendar: Calendar = .current) -> String? {
        deadline.map { deadline in
            let isDayOnly = calendar.startOfDay(for: deadline) == deadline || (isDeadlineOnly == true && isAllDay)
            return InterpretationChip.deadlineLabel(deadline, isAllDay: isDayOnly, now: now, calendar: calendar)
        }
    }
}
