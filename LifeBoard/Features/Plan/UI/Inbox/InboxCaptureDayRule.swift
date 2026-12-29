import Foundation

/// Which kind of date a capture's words name.
///
/// The composer files "call mom tomorrow" as the day to do it. A deadline is
/// something the person has to say: "by Friday", "due Friday".
enum InboxCaptureDayRule {
    static func saysDeadline(_ raw: String) -> Bool {
        TaskCaptureParser.pieces(raw).contains { piece in
            guard piece.kind == .date || piece.kind == .time else { return false }
            // "by Friday" is claimed whole; in "by tomorrow" and "due Friday"
            // the word stays in front of the piece.
            if piece.text.lowercased().hasPrefix("by ") { return true }
            guard let range = piece.sourceRange else { return false }
            let lead = (raw as NSString).substring(to: min(range.location, (raw as NSString).length))
            return matches(#"(?:^|\s)(?:by|due(?:\s+(?:on|by))?)\s*$"#, in: lead)
        }
    }

    /// "Paper due" once "Friday" is taken out of "Paper due Friday".
    static func withoutDeadlineWord(_ title: String) -> String {
        title.replacingOccurrences(
            of: #"\s+(?:by|due(?:\s+(?:on|by))?)$"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

/// What the Inbox says once a capture is filed: "Filed · Tomorrow".
enum InboxFilingReceipt {
    static func message(
        planned: Date?,
        due: Date?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        if let planned {
            return String(localized: "Filed · \(PlanReceipt.dayName(planned, now: now, calendar: calendar))")
        }
        if let due {
            return String(localized: "Filed · Due \(PlanReceipt.dayName(due, now: now, calendar: calendar))")
        }
        return String(localized: "Filed")
    }
}
