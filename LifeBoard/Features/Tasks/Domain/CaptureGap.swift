import Foundation

/// Something the text asks for that the parser did not turn into a value.
///
/// "Water plants every month" would otherwise save as a single task and say
/// nothing about the repeat.
enum CaptureGap: Hashable, CaseIterable, Sendable {
    case repeatPattern, reminder

    var field: CaptureValueField {
        switch self {
        case .repeatPattern: .repeatPattern
        case .reminder: .reminder
        }
    }

    static func gaps(in text: String, parsed: ParsedCapture, edits: CaptureEdits = CaptureEdits()) -> [CaptureGap] {
        allCases.filter { gap in
            gap.isRead(parsed) == false
                && gap.isDismissed(parsed) == false
                && edits.ignoredGaps.contains(gap) == false
                && edits.overrides.contains(gap.field) == false
                && gap.isMentioned(in: text)
        }
    }

    /// Whether the text asks for this and is about something else as well.
    func isMentioned(in text: String) -> Bool {
        guard let match = TaskCaptureParser.regexMatch(pattern, in: text) else { return false }
        return text.replacingCharacters(in: match.range, with: "").contains { $0.isLetter }
    }

    private func isRead(_ parsed: ParsedCapture) -> Bool {
        switch self {
        case .repeatPattern: parsed.repeatPattern != nil
        case .reminder: parsed.wantsReminder == true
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
            #"\bevery\s+(?:(?:other|single|few|last|first|second|third|fourth|two|three|four|five|six|\d+(?:st|nd|rd|th)?)\s+){0,2}"#
                + #"(?:days?|weeks?|months?|quarters?|years?|hours?|mornings?|afternoons?|evenings?|nights?|weekends?|week\s?days?|"#
                + #"(?:mon|tues|wednes|thurs|fri|satur|sun)days?|mon|tues?|wed|thu(?:rs)?|fri|sat|sun)\b"#
        case .reminder:
            #"\bremind(?:er)?\s+(?:me|at|on|in|\d+)\b"#
        }
    }
}
