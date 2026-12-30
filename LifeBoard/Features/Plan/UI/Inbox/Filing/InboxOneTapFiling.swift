import Foundation

enum InboxOneTapOutcome: Equatable, Sendable {
    case filed
    /// It named something that has to be settled first.
    case needsReview
    /// Nothing was filed; `mutationError` says so.
    case failed
    /// Already filed, or another change is being saved.
    case ignored
}

extension InboxStore {
    /// Whether the card already says everything filing would save: a day that is
    /// not over, nothing asked for but unread, and no other copy to choose from.
    func canFileInOneTap(_ item: InboxItem, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let draft = reviewDraft(for: item), item.title.contains(where: \.isNewline) == false else { return false }
        let dates = [draft.plannedDate, draft.dueDate].compactMap { $0 }
        guard let earliest = dates.min(), earliest >= calendar.startOfDay(for: now) else { return false }
        let parsed = TaskCaptureParser.parse(item.title, now: item.capturedAt)
        return CaptureGap.gaps(in: item.title, parsed: parsed).isEmpty
            && duplicateCandidates(for: item).isEmpty
    }

    /// Files a clear capture exactly as its chips read, plan and deadline apart.
    func fileInOneTap(_ item: InboxItem) async -> InboxOneTapOutcome {
        guard isMutating == false else { return .ignored }
        guard canFileInOneTap(item), let draft = reviewDraft(for: item) else { return .needsReview }
        // An unknown project files to the Inbox, which review says first.
        if let project = draft.commitRequest.projectName, await knowsProject(named: project) == false {
            return .needsReview
        }
        // A second tap may have filed it while the project was looked up.
        guard isMutating == false, items.contains(where: { $0.id == item.id }) else { return .ignored }
        return await fileCapture(item, draft: draft) ? .filed : .failed
    }
}

extension InboxCommitCoordinator {
    /// False as well when it cannot be told: review can always be opened.
    func knowsProject(named name: String) async -> Bool {
        (try? await writer.knowsProject(named: name)) ?? false
    }

    /// Whether a filed task was completed or edited after `date`.
    func hasChanged(taskID: UUID, since date: Date) async -> Bool {
        guard let task = try? await writer.task(id: taskID) else { return false }
        // Filing itself finishes within a moment of its receipt.
        return task.isComplete || task.updatedAt > date.addingTimeInterval(2)
    }
}

extension InboxCaptureCommitRequest {
    /// Two captures merged into one task keep the notes of both.
    func adding(details added: String?) -> InboxCaptureCommitRequest {
        guard let added, details?.contains(added) != true else { return self }
        return InboxCaptureCommitRequest(
            captureID: captureID,
            title: title,
            plannedDate: plannedDate,
            dueDate: dueDate,
            isAllDay: isAllDay,
            estimatedDuration: estimatedDuration,
            repeatPattern: repeatPattern,
            priority: priority,
            projectName: projectName,
            tagNames: tagNames,
            contextName: contextName,
            reminderTime: reminderTime,
            details: details.map { "\($0)\n\(added)" } ?? added
        )
    }
}
