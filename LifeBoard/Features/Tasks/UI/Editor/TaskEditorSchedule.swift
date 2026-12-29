import Foundation

/// When a task is, and what each change does to the rest of its schedule.
///
/// The planned day, the deadline and the reminder are three values: changing one
/// never writes another, except that a reminder set from a time follows it.
enum TaskEditorSchedule {
    /// The time of day the task starts, or nil when it has only a day. The rule
    /// is the task rows’ own: a midnight start equal to the deadline is a day.
    static func clockTime(of draft: TaskEditorDraft, calendar: Calendar = .current) -> String? {
        guard let start = draft.scheduledStartAt, draft.isAllDay == false else { return nil }
        return RowFact.text(
            start: start,
            planned: nil,
            due: draft.dueDate == start ? start : nil,
            duration: nil,
            now: start,
            calendar: calendar
        )
    }

    /// The start, only when it is a real time.
    static func timedStart(of draft: TaskEditorDraft, calendar: Calendar = .current) -> Date? {
        clockTime(of: draft, calendar: calendar) == nil ? nil : draft.scheduledStartAt
    }

    static func day(of draft: TaskEditorDraft, calendar: Calendar = .current) -> Date? {
        timedStart(of: draft, calendar: calendar)
            ?? draft.planning.planningDay?.startDate(calendar: calendar)
            ?? draft.scheduledStartAt
    }

    // MARK: Changes

    /// Another day at the same time of day, or just the day.
    static func settingDay(_ day: Date, on draft: TaskEditorDraft, now: Date = Date(), calendar: Calendar = .current) -> TaskEditorDraft {
        guard let start = timedStart(of: draft, calendar: calendar) else {
            return setting(.day(day), on: draft, now: now, calendar: calendar)
        }
        let time = calendar.dateComponents([.hour, .minute], from: start)
        let moved = calendar.date(bySettingHour: time.hour ?? 9, minute: time.minute ?? 0, second: 0, of: day) ?? day
        return setting(.timed(moved), on: draft, now: now, calendar: calendar)
    }

    static func setting(
        _ selection: TaskWhenSelection, on draft: TaskEditorDraft, now: Date = Date(), calendar: Calendar = .current
    ) -> TaskEditorDraft {
        let lead = timedStart(of: draft, calendar: calendar) == nil ? nil : reminderLead(of: draft, now: now, calendar: calendar)
        let result = selection.applying(to: draft, calendar: calendar)
        guard timedStart(of: result, calendar: calendar) != nil,
              let choice = CaptureReminderChoice.allCases.first(where: { $0 != .off && $0.lead == lead }) else { return result }
        return settingReminder(choice, on: result, now: now, calendar: calendar)
    }

    static func settingDeadline(_ date: Date?, on draft: TaskEditorDraft, calendar: Calendar = .current) -> TaskEditorDraft {
        var result = draft
        // The stored midnight only reads as a day beside the same deadline, so
        // keep the day as a day before the two part.
        if draft.scheduledStartAt != nil, timedStart(of: draft, calendar: calendar) == nil,
           let onlyDay = day(of: draft, calendar: calendar) {
            result = TaskWhenSelection.day(onlyDay).applying(to: draft, calendar: calendar)
        }
        result.dueDate = date
        return result
    }

    static func settingDuration(_ duration: TimeInterval?, on draft: TaskEditorDraft, calendar: Calendar = .current) -> TaskEditorDraft {
        var result = draft
        result.estimatedDuration = duration
        if let start = timedStart(of: draft, calendar: calendar) {
            result.scheduledEndAt = start.addingTimeInterval(max(duration ?? 30 * 60, 60))
        }
        return result
    }

    static func settingReminder(
        _ choice: CaptureReminderChoice, on draft: TaskEditorDraft, now: Date = Date(), calendar: Calendar = .current
    ) -> TaskEditorDraft {
        var result = draft
        result.alertReminderTime = choice.lead.map { reminderDate(for: draft, lead: $0, now: now, calendar: calendar) }
        return result
    }

    /// Seconds between the reminder and the task, or nil without a reminder.
    static func reminderLead(of draft: TaskEditorDraft, now: Date = Date(), calendar: Calendar = .current) -> TimeInterval? {
        guard let reminder = draft.alertReminderTime else { return nil }
        let base = timedStart(of: draft, calendar: calendar) ?? reminderDate(for: draft, lead: 0, now: now, calendar: calendar)
        return base.timeIntervalSince(reminder).rounded()
    }

    /// What a reminder counts back from.
    static func reminderBase(of draft: TaskEditorDraft, calendar: Calendar = .current) -> Date? {
        day(of: draft, calendar: calendar) ?? draft.dueDate
    }

    private static func reminderDate(for draft: TaskEditorDraft, lead: TimeInterval, now: Date, calendar: Calendar) -> Date {
        ParsedCapture.reminderDate(
            for: reminderBase(of: draft, calendar: calendar),
            isAllDay: timedStart(of: draft, calendar: calendar) == nil,
            lead: lead,
            now: now,
            calendar: calendar
        )
    }
}

/// What each chip in the task editor says. Pure so the wording is tested.
enum TaskEditorChipCopy {
    /// Always visible, in this order.
    static let fields = ["When", "Deadline", "Duration", "Reminder", "Repeat", "Project"]
    /// Under More.
    static let moreFields = ["Priority", "Tags"]

    static func value(
        for field: String,
        draft: TaskEditorDraft,
        projectName: String?,
        lifeAreaName: String? = nil,
        tagNames: [String],
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> String? {
        switch field {
        case "When":
            guard let day = TaskEditorSchedule.day(of: draft, calendar: calendar) else { return nil }
            let name = InterpretationChip.whenLabel(day, isAllDay: true, now: now, calendar: calendar)
            return TaskEditorSchedule.clockTime(of: draft, calendar: calendar).map { "\(name) \($0)" } ?? name
        case "Deadline":
            return draft.dueDate.map {
                String(localized: "Due \(InterpretationChip.whenLabel($0, isAllDay: true, now: now, calendar: calendar))")
            }
        case "Duration":
            guard let seconds = draft.estimatedDuration, seconds > 0 else { return nil }
            return LifeBoardDuration.text(seconds: seconds)
        case "Reminder":
            return draft.alertReminderTime.map { reminderText($0, draft: draft, calendar: calendar, now: now) }
        case "Repeat":
            return draft.repeatPattern?.receiptName
        case "Project":
            // The Inbox is the absence of a project; the area then names the place.
            return draft.projectID == ProjectConstants.inboxProjectID ? lifeAreaName : projectName
        case "Tags":
            guard let first = tagNames.sorted().first else { return nil }
            return tagNames.count == 1 ? "#\(first)" : "#\(first) +\(tagNames.count - 1)"
        case "Priority":
            return draft.priority == .low ? nil : draft.priority.displayName
        default:
            return nil
        }
    }

    /// "25 min planned · 40 min focused", or nil while no time was focused and
    /// the Duration chip says it all.
    static func focusLine(for draft: TaskEditorDraft) -> String? {
        guard TaskFocusTime.facts(planned: nil, focused: draft.actualDuration) != nil else { return nil }
        return TaskFocusTime.facts(planned: draft.estimatedDuration, focused: draft.actualDuration)
    }

    static func symbol(for field: String) -> String {
        switch field {
        case "When": "calendar"
        case "Deadline": "flag"
        case "Duration": "hourglass"
        case "Reminder": "bell"
        case "Project": "folder"
        case "Tags": "number"
        case "Priority": "exclamationmark"
        default: "repeat"
        }
    }

    /// The day is named only when it is not the task’s own.
    private static func reminderText(_ date: Date, draft: TaskEditorDraft, calendar: Calendar, now: Date) -> String {
        let taskDay = TaskEditorSchedule.day(of: draft, calendar: calendar) ?? now
        let when = calendar.isDate(date, inSameDayAs: taskDay)
            ? date.formatted(date: .omitted, time: .shortened)
            : InterpretationChip.whenLabel(date, isAllDay: false, now: now, calendar: calendar)
        return String(localized: "Reminder \(when)")
    }
}
