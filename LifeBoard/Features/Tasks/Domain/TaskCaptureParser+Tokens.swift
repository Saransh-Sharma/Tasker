import Foundation

extension TaskCaptureParser {
    // MARK: - Explicit tokens (#tag, +project, @context)

    struct TokenMatch {
        let value: String
        let range: Range<String.Index>
    }

    struct TokenMatches {
        var tags: [TokenMatch] = []
        var project: TokenMatch?
        var context: TokenMatch?

        var all: [TokenMatch] { tags + [project, context].compactMap { $0 } }

        /// De-duplicated case-insensitively, first spelling wins. Someone who
        /// writes "#Work ... #work" meant one tag.
        var tagValues: [String] {
            var seen: Set<String> = []
            return tags.compactMap { seen.insert($0.value.lowercased()).inserted ? $0.value : nil }
        }
    }

    /// Every token must begin with a letter.
    ///
    /// This is what keeps `@home` and `@3pm` apart: the time matchers accept a
    /// leading `@` before digits, so a context pattern that allowed digits would
    /// race them for the same substring and win, turning "call mom @3pm" into a
    /// task with a context named "3pm" and no time. Requiring a letter makes the
    /// two grammars disjoint by construction rather than by pass ordering.
    static func tokenMatches(in text: String) -> TokenMatches {
        var result = TokenMatches()
        result.tags = allMatches(#"(?<![\w])#([A-Za-z][\w-]*)"#, in: text)
        result.project = allMatches(#"(?<![\w])\+([A-Za-z][\w-]*)"#, in: text).first
        result.context = allMatches(#"(?<![\w])@([A-Za-z][\w-]*)"#, in: text).first
        return result
    }

    /// All non-overlapping matches, returning capture group 1 as the value and
    /// the whole match as the range to strip.
    private static func allMatches(_ pattern: String, in text: String) -> [TokenMatch] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: nsRange).compactMap { match in
            guard let full = Range(match.range, in: text),
                  match.numberOfRanges > 1,
                  let value = Range(match.range(at: 1), in: text) else { return nil }
            return TokenMatch(value: String(text[value]), range: full)
        }
    }
}

extension Notification.Name {
    /// A task was saved with a reminder, from any screen.
    static let lifeboardReminderSaved = Notification.Name("lifeboard.task.reminderSaved")
}

extension ParsedCapture {
    /// When the reminder should go off, or nil when none was asked for.
    ///
    /// A time is used as said. A day alone means that morning at 9. With
    /// neither, or a time already gone, it is an hour from now, on the hour.
    public func reminderDate(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard wantsReminder == true else { return nil }
        return Self.reminderDate(for: dueDate, isAllDay: isAllDay, lead: reminderLead ?? 0, now: now, calendar: calendar)
    }

    static func reminderDate(
        for due: Date?,
        isAllDay: Bool,
        lead: TimeInterval,
        now: Date,
        calendar: Calendar
    ) -> Date {
        let time = isAllDay ? due.flatMap { calendar.date(bySettingHour: 9, minute: 0, second: 0, of: $0) } : due
        if let time, time > now {
            let early = time.addingTimeInterval(-lead)
            return early > now ? early : time
        }
        let inAnHour = now.addingTimeInterval(60 * 60)
        guard let hour = calendar.dateInterval(of: .hour, for: inAnHour) else { return inAnHour }
        return hour.start == inAnHour ? inAnHour : hour.end
    }
}

extension TaskCaptureParser {
    /// "Remind me to…" at the start, or "…remind me" at the end. Tags and other
    /// tokens may still follow: "Call mom 3pm remind me #family".
    static func reminderRange(in text: String) -> Range<String.Index>? {
        let match = regexMatch(#"^(?:please\s+)?remind\s+me(?:\s+(?:to|about|that))?\s+(?=\S)"#, in: text)
            ?? regexMatch(#"\s+(?:and\s+)?remind\s+me[.!]?(?=(?:\s+(?:[#+@][A-Za-z][\w-]*|![A-Za-z]+|p[0-4]))*$)"#, in: text)
        return match?.range
    }

    struct PriorityMatch {
        let priority: TaskPriorityConfig.Priority
        let range: Range<String.Index>
    }

    static func firstPriorityMatch(in text: String) -> PriorityMatch? {
        if let m = regexMatch(#"(?<![\w])!(max|high|urgent|low|none)\b"#, in: text),
           let word = captured(m.groups, 1, in: text)?.lowercased() {
            let priority: TaskPriorityConfig.Priority
            switch word {
            case "max", "urgent": priority = .max
            case "high": priority = .high
            case "low": priority = .low
            default: priority = TaskPriorityConfig.Priority.none
            }
            return PriorityMatch(priority: priority, range: m.range)
        }
        // The Todoist/Linear convention people already type: p1 is the most
        // urgent. The old mapping followed the internal storage order, so
        // "p1" filed a task as Low. p4 (and a legacy p0) mean no priority.
        if let m = regexMatch(#"(?<![\w])p([0-4])\b"#, in: text),
           let raw = Int(captured(m.groups, 1, in: text) ?? "") {
            let priority: TaskPriorityConfig.Priority
            switch raw {
            case 1: priority = .max
            case 2: priority = .high
            case 3: priority = .low
            default: priority = TaskPriorityConfig.Priority.none
            }
            return PriorityMatch(priority: priority, range: m.range)
        }
        return nil
    }
}

/// One recognized piece of capture text, in the order it was written. The
/// composer shows each as a chip; removing it clears the value, not the words.
public struct CaptureTokenPiece: Equatable, Hashable, Sendable {
    public enum Kind: String, Equatable, Hashable, Sendable {
        case date, time, duration, repeatPattern, priority, project, tag, context, reminder, deadline
    }

    public let kind: Kind
    /// Exactly as typed, e.g. "fri", "3pm", "#health".
    public let text: String
    /// UTF-16 range in the original untrimmed input.
    public var sourceRange: NSRange? = nil
}

extension InterpretationChip {
    static func reminder(_ date: Date, _ sourceTexts: [String], _ now: Date, _ calendar: Calendar) -> InterpretationChip {
        .init(
            label: whenLabel(date, isAllDay: false, now: now, calendar: calendar),
            systemImage: "bell",
            sourceTexts: sourceTexts
        )
    }
}
