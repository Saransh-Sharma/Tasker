//
//  TaskCaptureParser.swift
//  LifeBoard
//
//  Lightweight, on-device natural-language date extraction for task capture.
//  Pure and synchronous: no I/O, no network. Used by lightning capture, the
//  headless AddTaskIntent, and the Share Extension so every capture entry point
//  understands phrases like "call mom tomorrow 3pm" without hidden magic — the
//  caller is expected to surface the inferred date as a correctable chip.
//

import Foundation

/// Result of parsing a raw capture string into a clean title and structured metadata.
///
/// Every field is a *proposal*. The caller is expected to render each one as a
/// correctable chip and commit nothing the user has not seen — see
/// `InboxStore.proposal(for:)`, which is the only production reader.
public struct ParsedCapture: Codable, Equatable, Hashable, Sendable {
    /// The title with any recognized tokens removed and whitespace collapsed.
    public let cleanTitle: String
    /// The resolved due date, if a date or time phrase was recognized.
    public let dueDate: Date?
    /// True when only a calendar day (no time of day) was recognized.
    public let isAllDay: Bool
    /// The substring(s) that were recognized and stripped, for display/undo. Nil when nothing matched.
    public let matchedText: String?
    /// Estimated work, from "for 45 min" / "for 1h30". Distinct from `dueDate`:
    /// "in 45 minutes" is when it is due, "for 45 minutes" is how long it takes.
    public let duration: TimeInterval?
    /// From `+name`. The name only — resolving it to a project ID needs the task
    /// repository, which this pure parser deliberately does not have.
    public let projectName: String?
    /// From `#tag`, in the order written, de-duplicated case-insensitively.
    public let tags: [String]
    /// From `@place`. Requires a letter after `@` so it can never swallow `@3pm`.
    public let context: String?
    /// From "every monday", "daily", "weekdays", "every 2 weeks".
    public let repeatPattern: TaskRepeatPattern?
    /// From `!high` / `p2`. Absent is not `.none` — `.none` is a priority the
    /// user chose, absent means they did not say.
    public let priority: TaskPriorityConfig.Priority?
    /// From "remind me to…". Optional so parses stored before it still decode.
    public let wantsReminder: Bool?
    /// Seconds before the task’s time the reminder goes off. Nil is at the time.
    public var reminderLead: TimeInterval?
    /// Values the person removed. Their words are still in `cleanTitle`.
    public var dismissals: [CaptureDismissal]?
    /// The latest day, from "by Friday" or "due Friday".
    public var deadline: Date?
    /// True when a deadline is the only date named. `dueDate` then repeats it,
    /// for readers that know one date; `plannedDay` is nil.
    public var isDeadlineOnly: Bool?
    /// From "every monday until Aug 3": a last day the saved rule has nowhere to
    /// keep. The repeat is set without it, and `CaptureGap` says so.
    public var unkeptRepeatEnd: Date?

    public init(
        cleanTitle: String,
        dueDate: Date?,
        isAllDay: Bool,
        matchedText: String?,
        duration: TimeInterval? = nil,
        projectName: String? = nil,
        tags: [String] = [],
        context: String? = nil,
        repeatPattern: TaskRepeatPattern? = nil,
        priority: TaskPriorityConfig.Priority? = nil,
        wantsReminder: Bool? = nil
    ) {
        self.cleanTitle = cleanTitle
        self.dueDate = dueDate
        self.isAllDay = isAllDay
        self.matchedText = matchedText
        self.duration = duration
        self.projectName = projectName
        self.tags = tags
        self.context = context
        self.repeatPattern = repeatPattern
        self.priority = priority
        self.wantsReminder = wantsReminder
    }

    /// The day to do it, as opposed to the day it is due.
    public var plannedDay: Date? { isDeadlineOnly == true ? nil : dueDate }

    /// Whether anything at all was recognized. Used to decide whether a review
    /// chip row is worth showing.
    public var hasProposals: Bool {
        dueDate != nil || duration != nil || projectName != nil
            || tags.isEmpty == false || context != nil
            || repeatPattern != nil || priority != nil || wantsReminder == true
    }
}

public enum TaskCaptureParser {

    /// Parses a raw capture string. `now`/`calendar` are injectable for deterministic tests.
    /// `plannedDay` is the day already chosen elsewhere, so "every week" repeats on it.
    public static func parse(
        _ raw: String,
        now: Date = Date(),
        calendar: Calendar = .current,
        dismissing dismissals: [CaptureDismissal] = [],
        plannedDay: Date? = nil
    ) -> ParsedCapture {
        parseWithPieces(raw, now: now, calendar: calendar, dismissing: dismissals, plannedDay: plannedDay).capture
    }

    /// The recognized pieces behind `parse`, in reading order. Empty when the
    /// parse claimed nothing (including when stripping would empty the title).
    public static func pieces(
        _ raw: String,
        now: Date = Date(),
        calendar: Calendar = .current,
        dismissing dismissals: [CaptureDismissal] = []
    ) -> [CaptureTokenPiece] {
        parseWithPieces(raw, now: now, calendar: calendar, dismissing: dismissals, plannedDay: nil).pieces
    }

    private static func parseWithPieces(
        _ raw: String,
        now: Date,
        calendar: Calendar,
        dismissing dismissals: [CaptureDismissal],
        plannedDay: Date?
    ) -> (capture: ParsedCapture, pieces: [CaptureTokenPiece]) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            return (ParsedCapture(cleanTitle: trimmed, dueDate: nil, isAllDay: false, matchedText: nil), [])
        }
        var pieceKinds: [Range<String.Index>: CaptureTokenPiece.Kind] = [:]

        var removalRanges: [Range<String.Index>] = []
        var matchedPieces: [(Range<String.Index>, String)] = []
        let dismissed = CaptureDismissal.active(dismissals, in: raw, now: now, calendar: calendar)
        var keptRanges: [Range<String.Index>] = []
        // What is still to be read. Quoted words belong to the title, and words
        // already claimed are hidden from the passes that follow. Hiding keeps
        // the length, so UTF-16 ranges carry over to `trimmed`.
        let unquoted = hidingQuotes(in: trimmed)
        var text = unquoted

        func hideClaimed() {
            text = masking((removalRanges + keptRanges).map { NSRange($0, in: trimmed) }, in: unquoted, with: claimedMark)
        }

        /// Leaves the words in the title and keeps later passes off them.
        func keep(_ range: Range<String.Index>) {
            if let range = Range(NSRange(range, in: text), in: trimmed) { keptRanges.append(range) }
        }

        /// Claims a range of `text` unless it collides with one already taken.
        /// Ordering below is therefore precedence: the first pass to claim a
        /// substring owns it. Dismissed words stay in the title, and no later
        /// pass may read them: "every monday" must not come back as a Monday.
        func claim(_ textRange: Range<String.Index>, as kind: CaptureTokenPiece.Kind) -> Bool {
            guard let range = Range(NSRange(textRange, in: text), in: trimmed),
                  (removalRanges + keptRanges).contains(where: { $0.overlaps(range) }) == false else { return false }
            if dismissed.contains(where: { $0.covers(kind, String(trimmed[range])) }) {
                keptRanges.append(range)
                return false
            }
            pieceKinds[range] = kind
            removalRanges.append(range)
            matchedPieces.append((range, String(trimmed[range])))
            return true
        }

        // 0) "Remind me to…" asks for an alert; it is not part of the title.
        //    "Remind Sam about Friday" is a task about Sam and stays whole.
        let wantsReminder = reminderRange(in: text).map { claim($0, as: .reminder) } ?? false
        hideClaimed()

        // 1) Explicit tokens. First because they are unambiguous punctuation the
        //    user typed deliberately, and because `@place` must be claimed before
        //    anything else can look at an `@`.
        var tokens = tokenMatches(in: text)
        tokens.tags = tokens.tags.filter { claim($0.range, as: .tag) }
        tokens.project = tokens.project.flatMap { claim($0.range, as: .project) ? $0 : nil }
        tokens.context = tokens.context.flatMap { claim($0.range, as: .context) ? $0 : nil }
        hideClaimed()

        // 2) Recurrence, before the date pass: "every monday" would otherwise be
        //    consumed by the weekday matcher and become a one-off due date, which
        //    silently turns a repeating commitment into a single task.
        var repeats: TaskRepeatPattern?
        var unkeptRepeatEnd: Date?
        if let match = everyRecurrenceMatch(in: text) {
            if let end = repeatEnd(in: text, after: match.range, now: now, calendar: calendar) {
                if let bounded = match.pattern.ending(on: end.day) {
                    let isRead = claim(match.range, as: .repeatPattern)
                    repeats = claim(end.range, as: .repeatPattern) && isRead ? bounded : nil
                } else {
                    // This rule cannot hold an end. The repeat is set, and the
                    // end stays in the title, where it can still be read.
                    if claim(match.range, as: .repeatPattern) { (repeats, unkeptRepeatEnd) = (match.pattern, end.day) }
                    keep(end.range)
                }
            } else if match.needsEnd == false, claim(match.range, as: .repeatPattern) {
                repeats = match.pattern
            }
        }
        hideClaimed()

        // 3) Duration, before the date pass so "for 45 min" cannot be misread by
        //    the "in N units" instant rule. The two are genuinely different
        //    claims: when it is due versus how long it takes.
        let durationMatch = firstDurationMatch(in: text).flatMap { claim($0.range, as: .duration) ? $0 : nil }

        // 4) Priority.
        let priorityMatch = firstPriorityMatch(in: text).flatMap { claim($0.range, as: .priority) ? $0 : nil }
        hideClaimed()

        // 5) "By Friday" and "due Friday" are the latest day, not the day to do
        //    it. Before the date pass, which would read "Friday" as a plan.
        var deadline: (dueDate: Date?, isAllDay: Bool) = (nil, false)
        if let match = deadlineMatch(in: text, readsTimeAlone: repeats == nil, now: now, calendar: calendar) {
            let due = resolveDueDate(date: match.date, time: match.time, now: now, calendar: calendar)
            if due.dueDate != nil, claim(match.range, as: .deadline) { deadline = due }
        }
        hideClaimed()

        // 6) "3-4pm" is a start and a length. "Tom" is looked for first, while
        //    the time after it can still be seen.
        let shortDay = shortDayMatch(in: text, now: now, calendar: calendar)
        let shortDayRange = shortDay.map { NSRange($0.range, in: text) }
        let rangeMatch = timeRangeMatch(in: text)
        var span: TimeRangeMatch?
        var spanWords: String?
        if let rangeMatch, claim(rangeMatch.range, as: .time) {
            span = rangeMatch
            spanWords = matchedPieces.last?.1.trimmingCharacters(in: .whitespaces)
        }
        hideClaimed()
        let spanLength = durationMatch == nil ? span?.length : nil
        let readsSpanLength = spanWords.map { words in dismissed.contains { $0.covers(.duration, words) } == false } ?? false

        // 7) Date phrase (relative words, weekdays, "in N units", or absolute via NSDataDetector).
        var dateMatch = firstDateMatch(in: text, now: now, calendar: calendar)
        if dateMatch == nil, let shortDay, let range = shortDayRange.flatMap({ Range($0, in: text) }) {
            dateMatch = DateMatch(phrase: shortDay.phrase, range: range)
        }
        if let resolved = dateMatch, claim(resolved.range, as: .date) == false { dateMatch = nil }
        hideClaimed()

        // 8) Time phrase. An instant ("in 2 hours") already has its time.
        var timeMatch = span == nil && dateMatch?.isInstant != true ? firstTimeMatch(in: text) : nil
        if let resolved = timeMatch, claim(resolved.range, as: .time) == false { timeMatch = nil }
        hideClaimed()

        // 9) "daily" or "weekly" as the last word. After every other pass, so
        //    "vitamins daily 9am" still ends in "daily".
        if repeats == nil, let match = trailingRecurrenceMatch(in: text), claim(match.range, as: .repeatPattern) {
            repeats = match.pattern
        }

        // Resolve the final due date from the date/time parts.
        var clock: (hour: Int, minute: Int)?
        if let span { clock = (span.hour, span.minute) } else if let timeMatch { clock = (timeMatch.hour, timeMatch.minute) }
        var resolution = resolveDueDate(
            date: dateMatch?.phrase,
            time: clock,
            now: now,
            calendar: calendar
        )
        // "Every monday 9am" starts on a Monday, not on the next 9:00.
        if dateMatch == nil, let due = resolution.dueDate, let repeats {
            resolution.dueDate = repeats.firstOccurrence(onOrAfter: due, calendar: calendar)
        }

        // A date phrase that matched but could not be resolved into an instant
        // (an invalid component combination, a DST gap) must not still cost the
        // user those words. Give them back rather than stripping text and having
        // no date to show for it.
        if resolution.dueDate == nil {
            func isDate(_ range: Range<String.Index>) -> Bool {
                pieceKinds[range] == .date || pieceKinds[range] == .time
            }
            removalRanges.removeAll(where: isDate)
            matchedPieces.removeAll { isDate($0.0) }
        }
        let isDeadlineOnly = resolution.dueDate == nil && deadline.dueDate != nil
        if isDeadlineOnly { resolution = deadline }

        let strippedCandidate = strippedTitle(from: trimmed, removing: removalRanges)
        // If stripping consumed the entire input, what looked like metadata was
        // really the whole title ("tomorrow", "#groceries"). Keep the original
        // text and claim nothing — a task called "" helps nobody.
        guard strippedCandidate.isEmpty == false else {
            return (ParsedCapture(cleanTitle: trimmed, dueDate: nil, isAllDay: false, matchedText: nil), [])
        }

        let orderedPieces = matchedPieces
            .sorted { $0.0.lowerBound < $1.0.lowerBound }
            .flatMap { piece -> [CaptureTokenPiece] in
                // "3-4pm" is two values: when, and how long.
                let isSpan = pieceKinds[piece.0] == .time && spanLength != nil && readsSpanLength
                let kinds = [pieceKinds[piece.0], isSpan ? .duration : nil].compactMap { $0 }
                return kinds.map { kind in
                    let base = raw.range(of: trimmed)?.lowerBound ?? raw.startIndex
                    let offset = raw[..<base].utf16.count
                    let range = NSRange(piece.0, in: trimmed)
                    return CaptureTokenPiece(kind: kind, text: piece.1.trimmingCharacters(in: .whitespaces),
                        sourceRange: NSRange(location: range.location + offset, length: range.length))
                }
            }

        let matchedText = matchedPieces
            .sorted { $0.0.lowerBound < $1.0.lowerBound }
            .map(\.1)
            .joined(separator: " ")

        var capture = ParsedCapture(
            // "Remind me to call mom" leaves "call mom"; keep the capital.
            cleanTitle: wantsReminder && trimmed.first?.isUppercase == true
                ? strippedCandidate.prefix(1).uppercased() + strippedCandidate.dropFirst()
                : strippedCandidate,
            dueDate: resolution.dueDate,
            isAllDay: resolution.dueDate == nil ? false : resolution.isAllDay,
            matchedText: matchedText.isEmpty ? nil : matchedText,
            duration: durationMatch?.seconds ?? (readsSpanLength ? spanLength : nil),
            projectName: tokens.project?.value,
            tags: tokens.tagValues,
            context: tokens.context?.value,
            repeatPattern: repeats?
                .repeating(on: resolution.dueDate ?? plannedDay ?? now, calendar: calendar),
            priority: priorityMatch?.priority,
            wantsReminder: wantsReminder ? true : nil
        )
        capture.dismissals = dismissed.isEmpty ? nil : dismissed
        capture.deadline = deadline.dueDate
        capture.isDeadlineOnly = isDeadlineOnly ? true : nil
        capture.unkeptRepeatEnd = unkeptRepeatEnd
        return (capture, orderedPieces)
    }

    // MARK: - Date resolution

    enum DatePhrase {
        case day(Date)          // a calendar day, all-day unless a time is also present
        case instant(Date)      // a precise instant (e.g. "in 2 hours") — time already known
        case eveningDay(Date)   // "tonight" — this day, default evening time unless time given
    }

    struct DateMatch {
        let phrase: DatePhrase
        let range: Range<String.Index>

        var isInstant: Bool {
            if case .instant = phrase { return true }
            return false
        }
    }

    static func resolveDueDate(
        date: DatePhrase?,
        time: (hour: Int, minute: Int)?,
        now: Date,
        calendar: Calendar
    ) -> (dueDate: Date?, isAllDay: Bool) {
        switch date {
        case .instant(let instant):
            return (instant, false)
        case .eveningDay(let day):
            let h = time?.hour ?? 19
            let m = time?.minute ?? 0
            return (calendar.date(bySettingHour: h, minute: m, second: 0, of: day), false)
        case .day(let day):
            if let time {
                return (calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day), false)
            }
            return (calendar.startOfDay(for: day), true)
        case .none:
            guard let time else { return (nil, false) }
            // Time only: today at h:m, rolling to tomorrow if already past.
            let today = calendar.startOfDay(for: now)
            guard let candidate = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: today) else {
                return (nil, false)
            }
            if candidate <= now {
                return (calendar.date(byAdding: .day, value: 1, to: candidate), false)
            }
            return (candidate, false)
        }
    }

    // MARK: - Date matching

    static func firstDateMatch(in text: String, now: Date, calendar: Calendar) -> DateMatch? {
        // "in N days/weeks/months/hours/minutes"
        if let m = regexMatch(#"\b(?:in)\s+(\d{1,3})\s+(day|days|week|weeks|month|months|hour|hours|min|mins|minute|minutes)\b"#, in: text),
           let value = Int(captured(m.groups, 1, in: text) ?? "") {
            let unit = (captured(m.groups, 2, in: text) ?? "").lowercased()
            switch unit {
            case "hour", "hours":
                if let d = calendar.date(byAdding: .hour, value: value, to: now) { return DateMatch(phrase: .instant(d), range: m.range) }
            case "min", "mins", "minute", "minutes":
                if let d = calendar.date(byAdding: .minute, value: value, to: now) { return DateMatch(phrase: .instant(d), range: m.range) }
            case "week", "weeks":
                if let d = calendar.date(byAdding: .day, value: value * 7, to: now) { return DateMatch(phrase: .day(d), range: m.range) }
            case "month", "months":
                if let d = calendar.date(byAdding: .month, value: value, to: now) { return DateMatch(phrase: .day(d), range: m.range) }
            default:
                if let d = calendar.date(byAdding: .day, value: value, to: now) { return DateMatch(phrase: .day(d), range: m.range) }
            }
        }

        // "tonight"
        if let m = regexMatch(#"\btonight\b"#, in: text) {
            return DateMatch(phrase: .eveningDay(calendar.startOfDay(for: now)), range: m.range)
        }
        // "today"
        if let m = regexMatch(#"\btoday\b"#, in: text) {
            return DateMatch(phrase: .day(calendar.startOfDay(for: now)), range: m.range)
        }
        // "tomorrow" / "tmrw" / "tmr"
        if let m = regexMatch(#"\b(?:tomorrow|tmrw|tmr)\b"#, in: text),
           let d = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) {
            return DateMatch(phrase: .day(d), range: m.range)
        }
        // "next weekend" / "this weekend" / "weekend" → upcoming Saturday
        if let m = regexMatch(#"\b(?:next\s+|this\s+)?weekend\b"#, in: text),
           let sat = nextWeekday(7, after: now, calendar: calendar, addWeek: text.lowercased().contains("next weekend")) {
            return DateMatch(phrase: .day(sat), range: m.range)
        }
        // "next week"
        if let m = regexMatch(#"\bnext\s+week\b"#, in: text),
           let d = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: now)) {
            return DateMatch(phrase: .day(d), range: m.range)
        }
        // Weekday names, optionally prefixed with this/next/on/by
        if let m = regexMatch(
            #"\b(?:(this|next|on|by)\s+)?(monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thurs|thu|friday|fri|saturday|sat|sunday|sun)\b"#,
            in: text
        ) {
            let prefix = (captured(m.groups, 1, in: text) ?? "").lowercased()
            let dayWord = (captured(m.groups, 2, in: text) ?? "").lowercased()
            // "next friday" is treated as the upcoming friday (not the one after) to match common intent.
            _ = prefix
            if let weekday = weekdayIndex(for: dayWord),
               let d = nextWeekday(weekday, after: now, calendar: calendar, addWeek: false) {
                return DateMatch(phrase: .day(d), range: m.range)
            }
        }

        // Absolute dates ("Sept 3", "12/25", "March 5 at 4pm") via NSDataDetector.
        if let m = dataDetectorDateMatch(in: text) {
            return m
        }

        return nil
    }

    static func weekdayIndex(for word: String) -> Int? {
        // Gregorian: 1 = Sunday ... 7 = Saturday
        switch word {
        case "sunday", "sun": return 1
        case "monday", "mon": return 2
        case "tuesday", "tue", "tues": return 3
        case "wednesday", "wed": return 4
        case "thursday", "thu", "thurs": return 5
        case "friday", "fri": return 6
        case "saturday", "sat": return 7
        default: return nil
        }
    }

    private static func nextWeekday(_ weekday: Int, after now: Date, calendar: Calendar, addWeek: Bool) -> Date? {
        let components = DateComponents(weekday: weekday)
        guard let next = calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime) else { return nil }
        let day = calendar.startOfDay(for: next)
        return addWeek ? calendar.date(byAdding: .day, value: 7, to: day) : day
    }

    private static func dataDetectorDateMatch(in text: String) -> DateMatch? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = detector.firstMatch(in: text, options: [], range: nsRange),
              let date = match.date,
              let range = Range(match.range, in: text) else { return nil }

        // A bare time ("3pm", "at 15:30") must not be claimed here.
        //
        // NSDataDetector has no reference-date parameter: it resolves against the
        // real current date in the device time zone and hands back a fully
        // resolved instant, which `resolveDueDate` then returns verbatim. That
        // silently bypassed this parser's injected `now`/`calendar` for every
        // time-only capture — so a capture queued from a widget yesterday and
        // drained today resolved to *today* at that time, and the resulting due
        // date was committed without review.
        //
        // The explicit time path below already resolves a bare time against the
        // injected clock and rolls it to tomorrow when it has passed, so the
        // correct fix is to let it own this input rather than to re-derive the
        // detector's answer. Dates carrying a real day component ("Sept 3",
        // "12/25", "March 5 at 4pm") still belong to the detector.
        if isTimeOnly(String(text[range])) { return nil }

        let matchedSubstring = String(text[range]).lowercased()
        // Treat as a precise instant only if the matched text carried a time component.
        let hasTime = matchedSubstring.contains(":")
            || matchedSubstring.contains("am")
            || matchedSubstring.contains("pm")
        return DateMatch(phrase: hasTime ? .instant(date) : .day(date), range: range)
    }

    /// Whether a detector match is nothing but a clock time.
    ///
    /// Decided by reusing `firstTimeMatch` rather than by pattern-matching the
    /// substring again: if the time expression covers the whole match once
    /// surrounding whitespace and a leading "at"/"by"/"@" are accounted for,
    /// there is no day component and the time-only path should own it.
    private static func isTimeOnly(_ matched: String) -> Bool {
        let trimmed = matched.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false, let time = firstTimeMatch(in: trimmed) else { return false }
        let remainder = trimmed
            .replacingCharacters(in: time.range, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return remainder.isEmpty
    }

    // MARK: - Regex helpers

    struct RegexMatch {
        let range: Range<String.Index>
        let groups: [NSRange]
    }

    static func regexMatch(_ pattern: String, in text: String) -> RegexMatch? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange),
              let range = Range(match.range, in: text) else { return nil }
        let groups = (0..<match.numberOfRanges).map { match.range(at: $0) }
        return RegexMatch(range: range, groups: groups)
    }

    static func allRegexMatches(_ pattern: String, in text: String) -> [RegexMatch] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)).compactMap { match in
            Range(match.range, in: text).map { range in
                RegexMatch(range: range, groups: (0..<match.numberOfRanges).map { match.range(at: $0) })
            }
        }
    }

    static func captured(_ groups: [NSRange], _ index: Int, in text: String) -> String? {
        guard index < groups.count, let range = Range(groups[index], in: text) else { return nil }
        return String(text[range])
    }

    // MARK: - Title stripping

    private static func strippedTitle(from text: String, removing ranges: [Range<String.Index>]) -> String {
        var result = text
        // Remove from the back so earlier indices stay valid.
        for range in ranges.sorted(by: { $0.lowerBound > $1.lowerBound }) {
            result.removeSubrange(range)
        }
        // Collapse whitespace and trim dangling connector words left behind ("at", "on", "by").
        let collapsed = result
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let withoutDanglingConnector = collapsed
            .replacingOccurrences(of: #"\s+(?:at|on|by|for|every)$"#, with: "", options: [.regularExpression, .caseInsensitive])
        // Orphaned sigils. The time grammar accepts a leading "@" but its match
        // range covers only the digits, so "call mom @3pm" used to strip "3pm"
        // and leave a trailing "@" in the title. Same for a "#" or "+" whose
        // word was claimed by another pass.
        let withoutOrphanSigil = withoutDanglingConnector
            .replacingOccurrences(of: #"\s*[@#+]\s*$"#, with: "", options: .regularExpression)
        return withoutOrphanSigil.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
