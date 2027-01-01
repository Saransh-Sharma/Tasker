import Foundation

/// Turns a reviewed capture into a canonical `TaskDefinition`.
///
/// This is the adapter half of `InboxTaskWriting`: the coordinator owns
/// ordering and reversal, and everything here is name-to-identifier resolution
/// against the repositories the parser deliberately does not have.
///
/// All three repository protocols are completion-based, so each call is bridged
/// with a checked continuation rather than reimplemented.
public struct CoreDataInboxTaskWriter: InboxTaskWriting {
    private let tasks: any TaskDefinitionRepositoryProtocol
    private let projects: any ProjectRepositoryProtocol
    private let tags: any TagRepositoryProtocol
    private let taskTagLinks: (any TaskTagLinkRepositoryProtocol)?

    public init(
        tasks: any TaskDefinitionRepositoryProtocol,
        projects: any ProjectRepositoryProtocol,
        tags: any TagRepositoryProtocol,
        taskTagLinks: (any TaskTagLinkRepositoryProtocol)? = nil
    ) {
        self.tasks = tasks
        self.projects = projects
        self.tags = tags
        self.taskTagLinks = taskTagLinks
    }

    // MARK: - InboxTaskWriting

    public func recoverLinks(for existing: TaskDefinition, from request: InboxCaptureCommitRequest) async throws {
        // The process may have exited between the definition and the sidecar
        // writes. Preserve later tags and only restore absent links.
        let incoming = try await tagIDs(for: request)
        let missing = Set(incoming).subtracting(existing.tagIDs)
        guard !missing.isEmpty else { return }
        try await replaceTagLinks(taskID: existing.id, tagIDs: existing.tagIDs + Array(missing))
    }

    private func tagIDs(for request: InboxCaptureCommitRequest) async throws -> [UUID] {
        let resolvedContext = Self.context(for: request.contextName)
        // An unrecognized "@somewhere" becomes a tag rather than being dropped.
        // The review chips showed it to the user; discarding it at commit time
        // would be the same silent-loss problem the chips exist to prevent, and
        // `TaskContext` is a closed enum that cannot grow to fit free text.
        var tagNames = request.tagNames
        if let contextName = request.contextName, resolvedContext == nil {
            tagNames.append(contextName)
        }
        return try await resolveTagIDs(named: tagNames)
    }

    public func createTask(_ request: InboxCaptureCommitRequest) async throws -> UUID {
        let projectID = try await resolveProjectID(named: request.projectName)
        let resolvedContext = Self.context(for: request.contextName)
        let tagIDs = try await self.tagIDs(for: request)

        let create = Self.createRequest(
            for: request,
            projectID: projectID,
            tagIDs: tagIDs,
            context: resolvedContext
        )

        let created: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            tasks.create(request: create) { continuation.resume(with: $0) }
        }
        do {
            try await replaceTagLinks(taskID: created.id, tagIDs: tagIDs)
        } catch {
            // The canonical definition row and its relationship sidecar are one
            // visible mutation. Leaving a partially-created task behind would
            // make retrying the capture create a duplicate.
            try? await deleteTask(id: created.id)
            throw error
        }
        return created.id
    }

    /// The stored shape of a filed capture, the same one the composer writes: a
    /// day is the planned day, a time on it is the scheduled start, and
    /// `dueDate` holds only a deadline the person named.
    static func createRequest(
        for request: InboxCaptureCommitRequest,
        projectID: UUID,
        tagIDs: [UUID],
        context: TaskContext?
    ) -> CreateTaskDefinitionRequest {
        let slot = scheduledSlot(for: request)
        // CoreDataTaskDefinitionRepository upserts by this stable ID.
        // A retry after the save but before queue removal finds the same row.
        var create = CreateTaskDefinitionRequest(
            id: request.captureID,
            title: request.title,
            details: request.details,
            projectID: projectID,
            plannedDate: request.plannedDate,
            dueDate: request.dueDate,
            scheduledStartAt: slot?.start,
            scheduledEndAt: slot?.end,
            isAllDay: request.isAllDay,
            createdAt: Date()
        )
        create.estimatedDuration = request.estimatedDuration
        create.repeatPattern = request.repeatPattern
        create.alertReminderTime = request.reminderTime
        create.tagIDs = tagIDs
        if let priority = request.priority { create.priority = priority }
        if let context { create.context = context }
        return create
    }

    /// Nil for a plan without a time.
    private static func scheduledSlot(for request: InboxCaptureCommitRequest) -> (start: Date, end: Date?)? {
        guard request.isAllDay == false, let planned = request.plannedDate else { return nil }
        let start = Calendar.current.dateInterval(of: .minute, for: planned)?.start ?? planned
        let end = request.estimatedDuration.flatMap { $0 > 0 ? start.addingTimeInterval($0) : nil }
        return (start, end)
    }

    public func deleteTask(id: UUID) async throws {
        let current = try await task(id: id)
        if let seriesID = current?.recurrenceSeriesID {
            try await deleteOccurrences(of: seriesID, exceptRoot: id)
        }
        try await replaceTagLinks(taskID: id, tagIDs: [])
        do {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, Error>) in
                tasks.delete(id: id) { continuation.resume(with: $0) }
            }
        } catch {
            if let current {
                try? await replaceTagLinks(taskID: current.id, tagIDs: current.tagIDs)
            }
            throw error
        }
    }

    /// A repeating task saved from the editor has already made its next
    /// occurrences; undoing the filing takes them with it.
    private func deleteOccurrences(of seriesID: UUID, exceptRoot rootID: UUID) async throws {
        let all: [TaskDefinition] = try await withCheckedThrowingContinuation { continuation in
            tasks.fetchAll { continuation.resume(with: $0) }
        }
        for occurrence in all where occurrence.recurrenceSeriesID == seriesID && occurrence.id != rootID {
            try await replaceTagLinks(taskID: occurrence.id, tagIDs: [])
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, Error>) in
                tasks.delete(id: occurrence.id) { continuation.resume(with: $0) }
            }
        }
    }

    public func moveTask(id: UUID, toProject projectID: UUID?) async throws {
        // A nil destination means "no project", which the schema expresses as
        // the Inbox project rather than a null column — every task belongs
        // somewhere, and Inbox is where untriaged work lives.
        // Written out rather than with `??` because its right-hand side is an
        // autoclosure, which cannot be async.
        let destination: UUID
        if let projectID {
            destination = projectID
        } else {
            destination = try await inboxProjectID()
        }
        var update = UpdateTaskDefinitionRequest(id: id)
        update.projectID = destination
        _ = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<TaskDefinition, Error>) in
            tasks.update(request: update) { continuation.resume(with: $0) }
        }
    }

    public func task(id: UUID) async throws -> TaskDefinition? {
        try await withCheckedThrowingContinuation { continuation in
            tasks.fetchTaskDefinition(id: id) { continuation.resume(with: $0) }
        }
    }

    public func mergeDestination(id: UUID) async throws -> InboxMergeDestinationSnapshot? {
        guard let task = try await task(id: id) else { return nil }
        let allTags: [TagDefinition] = try await withCheckedThrowingContinuation { continuation in
            tags.fetchAll { continuation.resume(with: $0) }
        }
        let tagNamesByID = Dictionary(uniqueKeysWithValues: allTags.map { ($0.id, $0.name) })
        let project: Project? = try await withCheckedThrowingContinuation { continuation in
            projects.fetchProject(withId: task.projectID) { continuation.resume(with: $0) }
        }
        return InboxMergeDestinationSnapshot(
            title: task.title,
            plannedDate: task.scheduledStartAt,
            dueDate: task.dueDate,
            isAllDay: task.isAllDay,
            estimatedDuration: task.estimatedDuration,
            repeatPattern: task.repeatPattern,
            priority: task.priority == .none ? nil : task.priority,
            projectName: project?.isInbox == true ? nil : project?.name,
            tagNames: task.tagIDs.compactMap { tagNamesByID[$0] },
            contextName: task.context == .anywhere ? nil : task.context.rawValue
        )
    }

    public func mergeTask(id: UUID, request: InboxCaptureCommitRequest) async throws -> TaskDefinition {
        guard let existing = try await task(id: id) else {
            throw InboxCommitFailure.mergeUnavailable
        }
        let resolvedContext = Self.context(for: request.contextName)
        var incomingTagNames = request.tagNames
        if let contextName = request.contextName, resolvedContext == nil {
            incomingTagNames.append(contextName)
        }
        let incomingTagIDs = try await resolveTagIDs(named: incomingTagNames)

        // The link table is the only store for a task's tags:
        // `CoreDataTaskDefinitionRepository` never reads
        // `UpdateTaskDefinitionRequest.tagIDs`, and it rehydrates `tagIDs` from
        // the links on the way back out. Assigning the union to the request
        // therefore did nothing, and writing `updated.tagIDs` to the links
        // afterwards wrote back the *pre-merge* set — so merging a capture into
        // a task that already had tags silently dropped the incoming one. Hold
        // the union locally and let it drive both the link write and the value
        // handed to the caller.
        let mergedTagIDs = Array(Set(existing.tagIDs).union(incomingTagIDs))
            .sorted { $0.uuidString < $1.uuidString }
        var update = UpdateTaskDefinitionRequest(id: id)
        update.title = request.title
        if let added = request.details, existing.details?.contains(added) != true {
            update.details = [existing.details, added]
                .compactMap { $0?.isEmpty == false ? $0 : nil }
                .joined(separator: "\n")
        }
        if let dueDate = request.dueDate {
            update.dueDate = dueDate
            update.isAllDay = request.isAllDay
        }
        if let plannedDate = request.plannedDate, plannedDate != existing.scheduledStartAt {
            let slot = Self.scheduledSlot(for: request)
            update.plannedDate = plannedDate
            update.isAllDay = request.isAllDay
            update.scheduledStartAt = slot?.start
            update.clearScheduledStartAt = slot == nil
            update.scheduledEndAt = slot?.end
            update.clearScheduledEndAt = slot?.end == nil
        }
        if let estimatedDuration = request.estimatedDuration {
            update.estimatedDuration = estimatedDuration
        } else if existing.estimatedDuration == nil {
            update.estimatedDuration = request.estimatedDuration
        }
        if let repeatPattern = request.repeatPattern {
            update.repeatPattern = repeatPattern
        } else if existing.repeatPattern == nil {
            update.repeatPattern = request.repeatPattern
        }
        if let priority = request.priority {
            update.priority = priority
        }
        if let resolvedContext {
            update.context = resolvedContext
        }
        if let projectName = request.projectName {
            update.projectID = try await resolveProjectID(named: projectName)
        }
        let updated: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            tasks.update(request: update) { continuation.resume(with: $0) }
        }
        do {
            try await replaceTagLinks(taskID: id, tagIDs: mergedTagIDs)
            var merged = updated
            merged.tagIDs = mergedTagIDs
            return merged
        } catch {
            // A failed relationship write must not leak the already-updated
            // definition. Restore both representations before surfacing the
            // error so the queue can safely remain untouched.
            _ = try? await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<TaskDefinition, Error>) in
                tasks.update(existing) { continuation.resume(with: $0) }
            }
            try? await replaceTagLinks(taskID: id, tagIDs: existing.tagIDs)
            throw error
        }
    }

    public func restoreTask(_ snapshot: TaskDefinition) async throws {
        let current = try await task(id: snapshot.id)
        let _: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            tasks.update(snapshot) { continuation.resume(with: $0) }
        }
        do {
            try await replaceTagLinks(taskID: snapshot.id, tagIDs: snapshot.tagIDs)
        } catch {
            if let current {
                _ = try? await withCheckedThrowingContinuation {
                    (continuation: CheckedContinuation<TaskDefinition, Error>) in
                    tasks.update(current) { continuation.resume(with: $0) }
                }
                try? await replaceTagLinks(taskID: current.id, tagIDs: current.tagIDs)
            }
            throw error
        }
    }

    public func knowsProject(named name: String) async throws -> Bool {
        let existing: Project? = try await withCheckedThrowingContinuation { continuation in
            projects.fetchProject(withName: name) { continuation.resume(with: $0) }
        }
        return existing != nil
    }

    // MARK: - Resolution

    /// Maps a parsed `@token` onto the closed `TaskContext` enum.
    ///
    /// Synonyms are included because people write where they are, not the
    /// vocabulary an enum happens to use: "work" and "desk" both mean office.
    static func context(for name: String?) -> TaskContext? {
        guard let name = name?.lowercased(), name.isEmpty == false else { return nil }
        switch name {
        case "anywhere": return .anywhere
        case "home", "house": return .home
        case "office", "work", "desk": return .office
        case "computer", "laptop", "mac": return .computer
        case "phone", "call", "calls": return .phone
        case "errands", "errand", "store", "shop": return .errands
        case "outdoor", "outdoors", "outside": return .outdoor
        case "gym", "workout": return .gym
        case "commute", "transit", "train": return .commute
        case "meeting", "meetings": return .meeting
        default: return nil
        }
    }

    private func resolveProjectID(named name: String?) async throws -> UUID {
        guard let name, name.isEmpty == false else { return try await inboxProjectID() }
        let existing: Project? = try await withCheckedThrowingContinuation { continuation in
            projects.fetchProject(withName: name) { continuation.resume(with: $0) }
        }
        // A capture naming an unknown project files into the Inbox rather than
        // creating one. Project creation is a deliberate act with its own
        // review; inventing projects from a typo would quietly litter the
        // sidebar, and the name survives on the review chip either way.
        if let existing { return existing.id }
        return try await inboxProjectID()
    }

    private func inboxProjectID() async throws -> UUID {
        let inbox: Project = try await withCheckedThrowingContinuation { continuation in
            projects.fetchInboxProject { continuation.resume(with: $0) }
        }
        return inbox.id
    }

    /// Get-or-create, matched case-insensitively.
    ///
    /// Unlike projects, tags *are* created on demand: a tag is a lightweight
    /// label with no structure behind it, and requiring the user to pre-create
    /// one would make `#tag` in a capture useless the first time it is typed.
    private func resolveTagIDs(named names: [String]) async throws -> [UUID] {
        guard names.isEmpty == false else { return [] }
        let existing: [TagDefinition] = try await withCheckedThrowingContinuation { continuation in
            tags.fetchAll { continuation.resume(with: $0) }
        }
        var byName = Dictionary(
            existing.map { ($0.name.lowercased(), $0.id) },
            uniquingKeysWith: { first, _ in first }
        )

        var result: [UUID] = []
        for name in names {
            let key = name.lowercased()
            if let id = byName[key] {
                result.append(id)
                continue
            }
            let definition = TagDefinition(id: UUID(), name: name, sortOrder: existing.count + result.count)
            let created: TagDefinition = try await withCheckedThrowingContinuation { continuation in
                tags.create(definition) { continuation.resume(with: $0) }
            }
            byName[key] = created.id
            result.append(created.id)
        }
        return result
    }

    private func replaceTagLinks(taskID: UUID, tagIDs: [UUID]) async throws {
        guard let taskTagLinks else { return }
        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, Error>) in
            taskTagLinks.replaceTagLinks(taskID: taskID, tagIDs: tagIDs) {
                continuation.resume(with: $0)
            }
        }
    }
}
