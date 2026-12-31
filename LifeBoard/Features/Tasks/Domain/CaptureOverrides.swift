import Foundation

/// A capture value with a picker of its own.
enum CaptureValueField: String, Hashable, CaseIterable, Sendable {
    case when, reminder, duration, repeatPattern
}

/// When a reminder goes off, counted from the task’s time.
enum CaptureReminderChoice: Hashable, CaseIterable, Sendable {
    case atTime, tenMinutesBefore, oneHourBefore, off

    /// Seconds before the task’s time, or nil for no reminder.
    var lead: TimeInterval? {
        switch self {
        case .atTime: 0
        case .tenMinutesBefore: 10 * 60
        case .oneHourBefore: 60 * 60
        case .off: nil
        }
    }

    /// The choices that still lie ahead. "10 min before" needs a time to be before.
    static func available(for due: Date?, isAllDay: Bool, now: Date = Date()) -> [CaptureReminderChoice] {
        allCases.filter { choice in
            guard let lead = choice.lead, lead > 0 else { return true }
            guard let due, isAllDay == false else { return false }
            return due.addingTimeInterval(-lead) > now
        }
    }
}

/// The repeats the composer’s picker offers.
enum CaptureRepeatChoice: Hashable, CaseIterable, Sendable {
    case daily, weekdays, weekly, everyTwoWeeks, monthly

    func pattern(on day: Date, calendar: Calendar = .current) -> TaskRepeatPattern {
        switch self {
        case .daily: .daily
        case .weekdays: .weekdays
        case .weekly: .weekly(.init(dayOf: day, calendar: calendar))
        // The same rule "every 2 weeks" writes when it is typed.
        case .everyTwoWeeks: .biweekly(.init(dayOf: day, calendar: calendar))
        case .monthly: .monthly(.onDate(calendar.component(.day, from: day)))
        }
    }
}

/// A time of day without a day.
struct CaptureClockTime: Hashable, Sendable {
    let hour: Int
    let minute: Int

    init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    init(_ date: Date, calendar: Calendar = .current) {
        self.init(hour: calendar.component(.hour, from: date), minute: calendar.component(.minute, from: date))
    }

    func on(_ day: Date, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
    }
}

enum CaptureValueChange: Equatable, Sendable {
    case day(Date)
    case time(CaptureClockTime)
    case reminder(CaptureReminderChoice)
    case duration(TimeInterval)
    case repeats(CaptureRepeatChoice)
}

/// Values picked on a chip. They win over what was typed, and the typed words
/// stay as they are.
///
/// Each one remembers the words it replaced. Typing around them changes
/// nothing; typing another date or time makes the newer words win.
struct CaptureOverrides: Equatable, Sendable {
    private struct Choice<Value: Equatable & Sendable>: Equatable, Sendable {
        let value: Value
        let words: [String]
    }

    private var day: Choice<Date>?
    private var time: Choice<CaptureClockTime>?
    private var reminder: Choice<CaptureReminderChoice>?
    private var duration: Choice<TimeInterval>?
    private var repeats: Choice<CaptureRepeatChoice>?

    var isEmpty: Bool { self == CaptureOverrides() }
    var turnsReminderOff: Bool { reminder?.value == .off }

    func contains(_ field: CaptureValueField) -> Bool {
        switch field {
        case .when: day != nil || time != nil
        case .reminder: reminder != nil
        case .duration: duration != nil
        case .repeatPattern: repeats != nil
        }
    }

    mutating func set(_ change: CaptureValueChange, in text: String, now: Date = Date(), calendar: Calendar = .current) {
        let words = Words(text, now: now, calendar: calendar)
        switch change {
        case .day(let value): day = .init(value: value, words: words[.date])
        case .time(let value): time = .init(value: value, words: words[.time])
        case .reminder(let value): reminder = .init(value: value, words: words[.reminder])
        case .duration(let value): duration = .init(value: value, words: words[.duration])
        case .repeats(let value): repeats = .init(value: value, words: words[.repeatPattern])
        }
    }

    mutating func clear(_ field: CaptureValueField) {
        switch field {
        case .when: (day, time) = (nil, nil)
        case .reminder: reminder = nil
        case .duration: duration = nil
        case .repeatPattern: repeats = nil
        }
    }

    /// Drops the choices whose words were since typed differently.
    mutating func keepCurrent(in text: String, now: Date = Date(), calendar: Calendar = .current) {
        guard isEmpty == false else { return }
        let words = Words(text, now: now, calendar: calendar)
        func kept<Value: Equatable & Sendable>(_ choice: Choice<Value>?, _ kind: CaptureTokenPiece.Kind) -> Choice<Value>? {
            choice.flatMap { words[kind].isEmpty || words[kind] == $0.words ? $0 : nil }
        }
        day = kept(day, .date)
        time = kept(time, .time)
        reminder = kept(reminder, .reminder)
        duration = kept(duration, .duration)
        repeats = kept(repeats, .repeatPattern)
    }

    func applied(to parsed: ParsedCapture, now: Date = Date(), calendar: Calendar = .current) -> ParsedCapture {
        guard isEmpty == false else { return parsed }
        let when = resolvedWhen(parsed, now: now, calendar: calendar)
        let picked = repeats?.value.pattern(on: when.date ?? now, calendar: calendar)
        // A picked rule that can stop on the typed last day does.
        let ending = parsed.unkeptRepeatEnd.flatMap { picked?.ending(on: $0) }
        var capture = ParsedCapture(
            cleanTitle: parsed.cleanTitle,
            dueDate: when.date,
            isAllDay: when.isAllDay,
            matchedText: parsed.matchedText,
            duration: duration?.value ?? parsed.duration,
            projectName: parsed.projectName,
            tags: parsed.tags,
            context: parsed.context,
            repeatPattern: ending ?? picked ?? parsed.repeatPattern,
            priority: parsed.priority,
            wantsReminder: reminder.map { $0.value.lead != nil } ?? parsed.wantsReminder
        )
        capture.reminderLead = reminder?.value.lead ?? parsed.reminderLead
        capture.dismissals = parsed.dismissals
        capture.unkeptRepeatEnd = ending == nil ? parsed.unkeptRepeatEnd : nil
        capture.deadline = parsed.deadline
        // A picked day is a plan beside the deadline.
        capture.isDeadlineOnly = contains(.when) ? nil : parsed.isDeadlineOnly
        return capture
    }

    private func resolvedWhen(_ parsed: ParsedCapture, now: Date, calendar: Calendar) -> (date: Date?, isAllDay: Bool) {
        guard day != nil || time != nil else { return (parsed.dueDate, parsed.isAllDay) }
        let typedTime = parsed.isAllDay ? nil : parsed.plannedDay.map { CaptureClockTime($0, calendar: calendar) }
        let clock = time?.value ?? typedTime
        guard let base = day?.value ?? parsed.plannedDay else {
            // A time alone is the next one to come, as when it is typed.
            guard let today = clock?.on(now, calendar: calendar) else { return (nil, false) }
            return (today > now ? today : calendar.date(byAdding: .day, value: 1, to: today), false)
        }
        // A time already gone today is no plan. The day stays, and the chip says so.
        if let date = clock?.on(base, calendar: calendar), date > now { return (date, false) }
        return (calendar.startOfDay(for: base), true)
    }

    /// The recognized words of a text, by kind.
    private struct Words {
        private let pieces: [CaptureTokenPiece]

        init(_ text: String, now: Date, calendar: Calendar) {
            pieces = TaskCaptureParser.pieces(text, now: now, calendar: calendar)
        }

        subscript(kind: CaptureTokenPiece.Kind) -> [String] {
            pieces.filter { $0.kind == kind }.map { $0.text.lowercased() }
        }
    }
}

/// Everything the person changed on the chips: values taken off, values picked,
/// and "not set" notes waved away. The draft text is never part of it.
struct CaptureEdits: Equatable, Sendable {
    var dismissals: [CaptureDismissal] = []
    var overrides = CaptureOverrides()
    var ignoredGaps: Set<CaptureGap> = []

    var isEmpty: Bool { self == CaptureEdits() }

    mutating func keepCurrent(from old: String, to new: String) {
        guard isEmpty == false else { return }
        // Typed over from scratch: nothing chosen for the old text belongs here.
        guard old.first == new.first || old.last == new.last else {
            self = CaptureEdits()
            return
        }
        dismissals = CaptureDismissal.active(dismissals, in: new)
        overrides.keepCurrent(in: new)
        ignoredGaps = ignoredGaps.filter { $0.isMentioned(in: new) }
    }
}

extension LifeThreadCaptureDraft {
    /// The draft read again from its text, with the chip edits applied.
    func reading(_ edits: CaptureEdits, now: Date = Date(), calendar: Calendar = .current) -> LifeThreadCaptureDraft {
        guard let seed, seed.parsedCapture != nil else { return self }
        let parsed = TaskCaptureParser.parse(text, now: now, calendar: calendar, dismissing: edits.dismissals)
        return LifeThreadCaptureDraft(
            id: id,
            kind: kind,
            text: text,
            attachments: attachments,
            destination: destination,
            seed: CaptureSeed(
                rawText: seed.rawText,
                parsedCapture: edits.overrides.applied(to: parsed, now: now, calendar: calendar),
                inputSource: seed.inputSource
            )
        )
    }
}

extension LifeThreadIntentResolution {
    func honouring(_ edits: CaptureEdits) -> LifeThreadIntentResolution {
        guard edits.isEmpty == false else { return self }
        switch self {
        case .captureDraft(let draft):
            return .captureDraft(draft.reading(edits))
        case .clarification(let request):
            return .clarification(ClarificationRequest(
                question: request.question,
                options: request.options.map { option in
                    guard case .captureDraft(let draft) = option.resolution else { return option }
                    return ClarificationOption(
                        id: option.id,
                        label: option.label,
                        systemImage: option.systemImage,
                        resolution: .captureDraft(draft.reading(edits))
                    )
                },
                originalText: request.originalText
            ))
        case .answer(let request):
            // Deleting "tomorrow" after picking Friday still leaves a task.
            guard edits.overrides.isEmpty == false,
                  QuickCaptureSavePolicy.looksLikeQuestion(request.prompt) == false,
                  QuickCaptureSavePolicy.looksLikeProse(request.prompt) == false else { return self }
            let draft = LifeThreadCaptureDraft(
                kind: .task,
                text: request.prompt,
                destination: request.destination,
                seed: CaptureSeed(rawText: request.prompt, parsedCapture: TaskCaptureParser.parse(request.prompt))
            )
            return .captureDraft(draft.reading(edits))
        case .transactionPreview, .navigation, .surfaceAction:
            return self
        }
    }
}

extension InterpretationChip {
    /// The value this chip shows, when it is one with a picker.
    var valueField: CaptureValueField? {
        switch systemImage {
        case "calendar": .when
        case "bell": .reminder
        case "timer": .duration
        case "repeat": .repeatPattern
        default: nil
        }
    }
}

extension LifeThreadComposerCoordinator {
    var captureDismissals: [CaptureDismissal] {
        get { captureEdits.dismissals }
        set { captureEdits.dismissals = newValue }
    }

    /// A value picked on a chip. The draft text is not touched.
    func choose(_ change: CaptureValueChange, now: Date = Date(), calendar: Calendar = .current) {
        guard case .captureDraft(let draft)? = interpretation?.resolution else { return }
        captureEdits.overrides.set(change, in: draft.text, now: now, calendar: calendar)
        showInterpretation(for: draft.reading(captureEdits, now: now, calendar: calendar))
    }

    /// Takes back a picked value, so the typed words count again.
    func clearOverride(_ field: CaptureValueField, now: Date = Date(), calendar: Calendar = .current) {
        guard case .captureDraft(let draft)? = interpretation?.resolution else { return }
        captureEdits.overrides.clear(field)
        showInterpretation(for: draft.reading(captureEdits, now: now, calendar: calendar))
    }

    /// The ✕ on a chip: a picked value goes first, then the typed one.
    func clear(_ item: ComposerChipItem) {
        switch item {
        case .value(let field, let chip):
            captureEdits.overrides.contains(field) ? clearOverride(field) : dismiss(chip)
        case .word(let chip):
            dismiss(chip)
        case .gap(let gap):
            captureEdits.ignoredGaps.insert(gap)
        case .unset:
            break
        }
    }
}
