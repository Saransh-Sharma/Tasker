import Foundation

extension TaskCaptureParser {
    // MARK: - Time matching

    struct TimeMatch {
        let hour: Int
        let minute: Int
        let range: Range<String.Index>
    }

    static func firstTimeMatch(in text: String) -> TimeMatch? {
        // 12-hour with meridiem: "3pm", "3:30 pm", "at 3pm"
        if let m = regexMatch(#"\b(?:at|by|@)?\s*(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b"#, in: text),
           let rawHour = Int(captured(m.groups, 1, in: text) ?? "") {
            let minute = Int(captured(m.groups, 2, in: text) ?? "") ?? 0
            let meridiem = (captured(m.groups, 3, in: text) ?? "").lowercased()
            var hour = rawHour % 12
            if meridiem == "pm" { hour += 12 }
            if (0...23).contains(hour), (0...59).contains(minute) {
                return TimeMatch(hour: hour, minute: minute, range: m.range)
            }
        }
        // "2p". The letter must touch the number, and "2a" is left alone: it is
        // more often a flat or a seat.
        if let m = regexMatch(#"\b(?:at|by|@)?\s*(1[0-2]|[1-9])(?::([0-5]\d))?p\b"#, in: text),
           let hour = Int(captured(m.groups, 1, in: text) ?? "") {
            let minute = Int(captured(m.groups, 2, in: text) ?? "") ?? 0
            return TimeMatch(hour: hour % 12 + 12, minute: minute, range: m.range)
        }
        // 24-hour explicit: "15:00", "at 9:30"
        if let m = regexMatch(#"\b(?:at|by|@)?\s*(\d{1,2}):(\d{2})\b"#, in: text),
           let hour = Int(captured(m.groups, 1, in: text) ?? ""),
           let minute = Int(captured(m.groups, 2, in: text) ?? ""),
           (0...23).contains(hour), (0...59).contains(minute) {
            return TimeMatch(hour: hour, minute: minute, range: m.range)
        }
        // "noon" / "midday" / "midnight"
        if let m = regexMatch(#"\b(?:noon|midday)\b"#, in: text) {
            return TimeMatch(hour: 12, minute: 0, range: m.range)
        }
        if let m = regexMatch(#"\bmidnight\b"#, in: text) {
            return TimeMatch(hour: 0, minute: 0, range: m.range)
        }
        // Bare "at H" with no meridiem — heuristic: 1–6 → afternoon/evening, 7–11 → morning, 12 → noon.
        if let m = regexMatch(#"\b(?:at|@)\s*(\d{1,2})\b"#, in: text),
           let rawHour = Int(captured(m.groups, 1, in: text) ?? "") {
            let hour: Int
            switch rawHour {
            case 1...6: hour = rawHour + 12
            case 7...11: hour = rawHour
            case 12: hour = 12
            case 0: hour = 0
            case 13...23: hour = rawHour
            default: return nil
            }
            return TimeMatch(hour: hour, minute: 0, range: m.range)
        }
        return nil
    }

    // MARK: - A start and an end

    struct TimeRangeMatch {
        let hour: Int
        let minute: Int
        let length: TimeInterval
        let range: Range<String.Index>
    }

    /// "3-4pm", "9:30-10:00", "from 3 to 4pm": a start and a length.
    ///
    /// Two bare numbers are not a time ("pages 10-12"): one side needs am or pm,
    /// or both need minutes.
    static func timeRangeMatch(in text: String) -> TimeRangeMatch? {
        let clock = #"(\d{1,2})(?::([0-5]\d))?\s*(am|pm|p)?"#
        let pattern = #"(?<![\w:./-])(?:from\s+|at\s+|@\s*)?"# + clock
            + #"\s*(?:-|\x{2013}|to\b)\s*"# + clock + #"(?![\w:/-])"#
        return allRegexMatches(pattern, in: text).lazy.compactMap { timeRange($0, in: text) }.first
    }

    private static func timeRange(_ match: RegexMatch, in text: String) -> TimeRangeMatch? {
        func number(_ group: Int) -> Int? { captured(match.groups, group, in: text).flatMap(Int.init) }
        func isAfternoon(_ group: Int) -> Bool? {
            captured(match.groups, group, in: text).map { $0.lowercased().hasPrefix("p") }
        }
        /// Minutes since midnight, or nil for an hour the clock does not have.
        func minutes(_ hour: Int, _ minute: Int?, _ afternoon: Bool?) -> Int? {
            guard let afternoon else { return hour < 24 ? hour * 60 + (minute ?? 0) : nil }
            guard (1...12).contains(hour) else { return nil }
            return (hour % 12 + (afternoon ? 12 : 0)) * 60 + (minute ?? 0)
        }
        let startHalf = isAfternoon(3), endHalf = isAfternoon(6)
        guard let startHour = number(1), let endHour = number(4),
              startHalf != nil || endHalf != nil || (number(2) != nil && number(5) != nil),
              var start = minutes(startHour, number(2), startHalf ?? endHalf),
              var end = minutes(endHour, number(5), endHalf ?? startHalf) else { return nil }
        let halfDay = 12 * 60
        if end <= start {
            if startHalf == nil, endHalf == true {
                start -= halfDay // 11-1pm
            } else if startHalf == nil, endHalf == false {
                start += halfDay // 11-1am
                end += 2 * halfDay
            } else {
                end += halfDay // 11:30-1:00
                if end <= start { end += halfDay } // 10pm-1am
            }
        }
        guard start >= 0, (1..<halfDay).contains(end - start) else { return nil }
        return TimeRangeMatch(
            hour: start / 60,
            minute: start % 60,
            length: TimeInterval((end - start) * 60),
            range: match.range
        )
    }

    // MARK: - Duration

    struct DurationMatch {
        let seconds: TimeInterval
        let range: Range<String.Index>
    }

    /// Estimated effort, always introduced by "for".
    ///
    /// The keyword is required rather than inferred. A bare "45 min" in a
    /// capture is far more often part of the thing being described ("45 min
    /// yoga video") than an estimate, and guessing wrong writes a number into a
    /// field the user never filled in.
    static func firstDurationMatch(in text: String) -> DurationMatch? {
        // "for 1h30" / "for 1h 30m" — the trailing "m" is optional, because
        // "1h30" is the commonest spelling and requiring it silently dropped the
        // whole match rather than the minutes.
        if let m = regexMatch(#"\bfor\s+(\d{1,2})\s*h(?:ours?|rs?)?\s*(\d{1,2})\s*(?:m(?:in(?:ute)?s?)?)?\b"#, in: text),
           let hours = Int(captured(m.groups, 1, in: text) ?? ""),
           let minutes = Int(captured(m.groups, 2, in: text) ?? ""),
           minutes < 60 {
            return DurationMatch(seconds: TimeInterval(hours * 3600 + minutes * 60), range: m.range)
        }
        // "for 2 hours" / "for 2h"
        if let m = regexMatch(#"\bfor\s+(\d{1,2})(?:\.(\d))?\s*h(?:ours?|rs?)?\b"#, in: text),
           let hours = Int(captured(m.groups, 1, in: text) ?? "") {
            let tenths = Int(captured(m.groups, 2, in: text) ?? "") ?? 0
            return DurationMatch(seconds: TimeInterval(hours * 3600 + tenths * 360), range: m.range)
        }
        // "for 45 minutes" / "for 45m"
        if let m = regexMatch(#"\bfor\s+(\d{1,3})\s*m(?:in(?:ute)?s?)?\b"#, in: text),
           let minutes = Int(captured(m.groups, 1, in: text) ?? ""), minutes > 0 {
            return DurationMatch(seconds: TimeInterval(minutes * 60), range: m.range)
        }
        return nil
    }
}
