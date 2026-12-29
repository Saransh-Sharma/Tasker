import Foundation
import LifeBoardDomain

/// The first capture, from the words on screen to the record that is written.
///
/// The preview and the commit both read `LifeMapStagedCapture.parsed`, so the
/// task cannot be saved with a day or a time the person did not see.
@MainActor
enum OnboardingCapturePlan {
    /// Reads a sentence the way the composer does, keeping in the title
    /// whatever a new workspace cannot file: `#tag`, `+project` and `@place`.
    ///
    /// In the evening a task without a day lands on tomorrow. It is decided
    /// here, so the preview, the saved task, Ready and Home all say it.
    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> ParsedCapture {
        let parsed = TaskCaptureParser.parse(text, now: now, calendar: calendar)
        let unfiled = parsed.tags.map { "#\($0)" }
            + [parsed.projectName.map { "+\($0)" }, parsed.context.map { "@\($0)" }].compactMap { $0 }
        // Asking for a reminder without a day means tonight.
        let landing = parsed.dueDate == nil && parsed.wantsReminder != true
            ? FirstDay.eveningLanding(now: now, calendar: calendar) : nil
        return ParsedCapture(
            cleanTitle: ([parsed.cleanTitle] + unfiled).joined(separator: " "),
            dueDate: parsed.dueDate ?? landing,
            isAllDay: landing != nil || parsed.isAllDay,
            matchedText: parsed.matchedText,
            duration: parsed.duration,
            repeatPattern: parsed.repeatPattern,
            priority: parsed.priority,
            wantsReminder: parsed.wantsReminder
        )
    }

    /// What the preview line says: day and time, reminder, length, repeat,
    /// priority. The composer's own chip labels.
    static func facts(for capture: LifeMapStagedCapture, now: Date = Date(), calendar: Calendar = .current) -> [String] {
        guard let parsed = capture.parsed else { return [] }
        return InterpretationChip
            .taskChips(rawText: capture.text, parsed: parsed, now: now, calendar: calendar)
            .map(\.label)
    }

    /// The title the capture was saved with.
    nonisolated static func savedTitle(for capture: LifeMapStagedCapture) -> String {
        guard capture.kind == .task, let title = capture.parsed?.cleanTitle, title.isEmpty == false else {
            return capture.text
        }
        return title
    }

    /// "Fri 3:00 PM", or `nil` for a journal entry or a task without a day.
    nonisolated static func when(for capture: LifeMapStagedCapture, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard capture.kind == .task, let parsed = capture.parsed, let date = parsed.dueDate else { return nil }
        return InterpretationChip.whenLabel(date, isAllDay: parsed.isAllDay, now: now, calendar: calendar)
    }

    /// The task as previewed. A time becomes a scheduled start on that day, a
    /// day alone is planned for the day, and a reminder is set only when the
    /// text asked for one.
    static func task(
        for capture: LifeMapStagedCapture,
        lifeAreaID: UUID?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> CreateTaskDefinitionRequest {
        let parsed = capture.parsed ?? parse(capture.text, now: now, calendar: calendar)
        var request = plainTask(for: capture, lifeAreaID: lifeAreaID)
        if parsed.cleanTitle.isEmpty == false { request.title = parsed.cleanTitle }
        request.estimatedDuration = parsed.duration
        request.repeatPattern = parsed.repeatPattern
        request.alertReminderTime = parsed.reminderDate(now: now, calendar: calendar)
        if let priority = parsed.priority { request.priority = priority }
        guard let date = parsed.dueDate else { return request }

        if parsed.isAllDay {
            request.plannedDate = calendar.startOfDay(for: date)
            request.isAllDay = true
        } else {
            let start = calendar.dateInterval(of: .minute, for: date)?.start ?? date
            let length = parsed.duration ?? AddTaskViewModel.defaultEstimatedDuration
            request.plannedDate = start
            request.scheduledStartAt = start
            request.scheduledEndAt = start.addingTimeInterval(length)
            request.estimatedDuration = length
        }
        return request
    }

    /// Every word as typed, with nothing read into it.
    static func plainTask(for capture: LifeMapStagedCapture, lifeAreaID: UUID?) -> CreateTaskDefinitionRequest {
        CreateTaskDefinitionRequest(
            id: capture.id,
            title: capture.text,
            projectID: ProjectConstants.inboxProjectID,
            projectName: ProjectConstants.inboxProjectName,
            lifeAreaID: lifeAreaID,
            priority: .low,
            type: .morning,
            energy: .medium,
            category: .general,
            context: .anywhere,
            planningBucket: .thisWeek
        )
    }
}

/// Puts the first capture where the Journal tab looks for it: a text block on
/// today's journal day, the same record `JournalStore.appendText` writes.
enum OnboardingJournalEntry {
    struct StoreUnavailable: Error {}

    /// The block carries the capture's id, so a retried commit adds nothing.
    /// The Journal rebuilds its search index when it first opens.
    static func append(
        id: UUID,
        text: String,
        to repository: any PhaseIIRepository,
        now: Date = Date()
    ) async throws {
        var day = try await repository.fetchJournalDay(containing: now) ?? JournalDayValue(day: now)
        guard day.blocks.contains(where: { $0.id == id }) == false else { return }
        day.blocks.append(JournalBlockValue(
            id: id,
            dayID: day.id,
            kind: .text,
            text: text,
            createdAt: now,
            updatedAt: now,
            ordinal: day.blocks.count
        ))
        day.updatedAt = now
        try await repository.saveJournalDay(day)
    }
}
