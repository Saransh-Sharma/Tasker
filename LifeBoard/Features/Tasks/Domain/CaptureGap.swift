import Foundation

/// Something the text asks for that the parser did not turn into a value.
///
/// "Tidy desk every 3 weeks" would otherwise save as a single task and say
/// nothing about the repeat.
enum CaptureGap: Hashable, CaseIterable, Sendable {
    case repeatPattern, reminder
    /// The repeat is set, but the last day named with it is not.
    case repeatEnd

    var field: CaptureValueField {
        switch self {
        case .repeatPattern, .repeatEnd: .repeatPattern
        case .reminder: .reminder
        }
    }

    /// Its own name beside the repeat chip, which shares its picker.
    var id: String { self == .repeatEnd ? "repeatEnd" : field.rawValue }

    static func gaps(in text: String, parsed: ParsedCapture, edits: CaptureEdits = CaptureEdits()) -> [CaptureGap] {
        allCases.filter { gap in
            gap.isRead(parsed) == false
                && gap.isDismissed(parsed) == false
                && edits.ignoredGaps.contains(gap) == false
                // Picking another repeat does not set the end.
                && (gap == .repeatEnd || edits.overrides.contains(gap.field) == false)
                && gap.isMentioned(in: text)
        }
    }

    /// Whether the text asks for this and is about something else as well.
    func isMentioned(in text: String) -> Bool {
        let unquoted = TaskCaptureParser.hidingQuotes(in: text)
        guard let range = mention(in: unquoted) else { return false }
        return (text as NSString).replacingCharacters(in: range, with: "").contains { $0.isLetter }
    }

    private func mention(in text: String) -> NSRange? {
        let match = TaskCaptureParser.regexMatch(pattern, in: text)
            ?? (self == .repeatPattern ? Self.unfinishedEvery(in: text) : nil)
        return match.map { NSRange($0.range, in: text) }
    }

    /// "Stretch every", "Stretch every 3" or "Stretch every mo" at the end of
    /// the text: the rest of the rule is still to come. "Read every chapter" is
    /// finished and is not a repeat.
    private static func unfinishedEvery(in text: String) -> TaskCaptureParser.RegexMatch? {
        let pattern = #"\bevery(?:\s+"# + quantifier + #"){0,2}(?:\s+([a-z]+))?[\s.\x{2026}]*$"#
        guard let match = TaskCaptureParser.regexMatch(pattern, in: text) else { return nil }
        guard let word = TaskCaptureParser.captured(match.groups, 1, in: text)?.lowercased() else { return match }
        return unitNames.contains { $0.hasPrefix(word) } ? match : nil
    }

    private static let quantifier =
        #"(?:other|single|few|last|first|second|third|fourth|two|three|four|five|six|\d+(?:st|nd|rd|th)?)\b"#
    private static let unitNames = [
        "day", "week", "month", "quarter", "year", "hour", "morning", "afternoon", "evening", "night", "weekend",
        "weekday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "other", "single"
    ]

    private func isRead(_ parsed: ParsedCapture) -> Bool {
        switch self {
        case .repeatPattern: parsed.repeatPattern != nil
        case .reminder: parsed.wantsReminder == true
        case .repeatEnd: parsed.unkeptRepeatEnd == nil
        }
    }

    private func isDismissed(_ parsed: ParsedCapture) -> Bool {
        let dismissed: CaptureDismissal.Field = self == .reminder ? .reminder : .repeatPattern
        return parsed.dismissals?.contains { $0.field == dismissed } == true
    }

    /// "Every" counts only before a stretch of time, so "Read every chapter" is
    /// left alone. "Remind Sam" is a task about Sam; "remind me" is not.
    private var pattern: String {
        switch self {
        case .repeatPattern:
            #"\bevery\s+(?:"# + Self.quantifier + #"\s+){0,2}"#
                + #"(?:days?|weeks?|months?|quarters?|years?|hours?|mornings?|afternoons?|evenings?|nights?|weekends?|week\s?days?|"#
                + #"(?:mon|tues|wednes|thurs|fri|satur|sun)days?|mon|tues?|wed|thu(?:rs)?|fri|sat|sun)\b"#
                + #"|(?<![\w-])(?:daily|weekly|weekdays|monthly)\s+(?:until|till|ending)\b"#
                + #"|\blast\s+(?:week|work)\s?day\s+of\s+(?:the|every|each)\s+month\b"#
        case .reminder:
            #"\bremind(?:er)?\s+(?:me|at|on|in|\d+)\b"#
        case .repeatEnd:
            #"\b(?:until|till|ending)\b"#
        }
    }
}
