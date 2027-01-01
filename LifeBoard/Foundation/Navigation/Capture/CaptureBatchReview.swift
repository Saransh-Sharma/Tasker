import Foundation
import Observation

/// One task in the list, read live as it is edited.
///
/// Each row is a composer of its own without a screen, so its chips, pickers and
/// ✕ behave exactly as they do under the field.
@MainActor
@Observable
final class CaptureBatchRow: Identifiable {
    let id = UUID()
    let composer = LifeThreadComposerCoordinator()

    init(_ text: String) {
        self.text = text
    }

    var text: String {
        get { composer.draftText }
        set {
            composer.draftText = newValue
            read()
        }
    }

    /// What will be saved, or nil for a row left blank.
    var entry: CaptureBatchEntry? {
        let raw = trimmedText
        guard raw.isEmpty == false, let parsed = composer.interpretation?.taskCapture else { return nil }
        return CaptureBatchEntry(rawText: raw, parsed: parsed, taskID: id)
    }

    private var trimmedText: String { composer.draftText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func read() {
        let raw = trimmedText
        guard raw.isEmpty == false else { return composer.dismissInterpretation() }
        let draft = LifeThreadCaptureDraft(
            kind: .task,
            text: raw,
            destination: composer.destination,
            seed: CaptureSeed(rawText: raw, parsedCapture: TaskCaptureParser.parse(raw))
        )
        composer.showInterpretation(for: draft.reading(composer.captureEdits))
    }
}

/// The tasks found in one text, before any of them is saved.
@MainActor
@Observable
final class CaptureBatchReview: Identifiable {
    let id = UUID()
    private(set) var rows: [CaptureBatchRow]

    init(_ texts: [String]) {
        rows = texts.map { CaptureBatchRow($0) }
    }

    var entries: [CaptureBatchEntry] { rows.compactMap { $0.entry } }

    func remove(_ row: CaptureBatchRow) {
        rows.removeAll { $0.id == row.id }
    }
}

struct CaptureBatchEntry: Equatable, Sendable {
    let rawText: String
    let parsed: ParsedCapture
    /// A retry of a partially rolled-back save must target the same row.
    /// Two lines with identical text are still two distinct tasks.
    var taskID = UUID()
}

extension CaptureBatchEntry {
    /// The task this row says, filled in the way a single capture is.
    ///
    /// A project or place that does not exist goes back into the title: those
    /// are the person’s words.
    @MainActor
    func request(
        projects: [Project],
        tagIDs: [String: UUID],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> CreateTaskDefinitionRequest {
        let project = parsed.projectName.flatMap { name in
            projects.first { CaptureTokenCompletion.normalized($0.name) == CaptureTokenCompletion.normalized(name) }
        }
        let context = parsed.context.flatMap { AddTaskViewModel.taskContext(matching: $0) }
        var title = parsed.cleanTitle.isEmpty ? rawText : parsed.cleanTitle
        if let place = parsed.context, context == nil { title += " @\(place)" }
        if let name = parsed.projectName, project == nil { title += " +\(name)" }

        let length = parsed.duration ?? AddTaskViewModel.defaultEstimatedDuration
        var request = CreateTaskDefinitionRequest(
            id: taskID,
            title: title,
            projectID: project?.id ?? ProjectConstants.inboxProjectID,
            projectName: project?.name ?? ProjectConstants.inboxProjectName,
            lifeAreaID: project?.lifeAreaID,
            dueDate: parsed.deadline,
            tagIDs: parsed.tags.compactMap { tagIDs[$0.lowercased()] },
            context: context ?? .anywhere,
            alertReminderTime: parsed.reminderDate(now: now, calendar: calendar),
            estimatedDuration: length,
            repeatPattern: parsed.repeatPattern
        )
        if let priority = parsed.priority { request.priority = priority }
        if let planned = parsed.plannedDay, parsed.isAllDay == false {
            let start = calendar.dateInterval(of: .minute, for: planned)?.start ?? planned
            request.plannedDate = start
            request.scheduledStartAt = start
            request.scheduledEndAt = start.addingTimeInterval(length)
        } else if let day = parsed.plannedDay ?? parsed.firstRepeatDay(now: now, calendar: calendar) {
            request.plannedDate = calendar.startOfDay(for: day)
            request.isAllDay = true
        }
        return request
    }
}

enum CaptureBatchReceiptText {
    /// "Added 5 tasks · 3 tomorrow": the day most of them are planned for.
    static func message(
        for requests: [CreateTaskDefinitionRequest],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let count = requests.count
        let days = Dictionary(grouping: requests.compactMap(\.plannedDate)) { calendar.startOfDay(for: $0) }
        let busiest = days.max { left, right in
            left.value.count == right.value.count ? left.key > right.key : left.value.count < right.value.count
        }
        guard let busiest else {
            return count == 1 ? String(localized: "Added 1 task to Inbox") : String(localized: "Added \(count) tasks to Inbox")
        }
        let name = InterpretationChip.whenLabel(busiest.key, isAllDay: true, now: now, calendar: calendar)
        let isNear = [String(localized: "Today"), String(localized: "Tomorrow")].contains(name)
        let added = count == 1 ? String(localized: "Added 1 task") : String(localized: "Added \(count) tasks")
        return "\(added) · \(busiest.value.count) \(isNear ? name.lowercased() : name)"
    }
}

/// Saves a reviewed list: finds its projects, adds the tags it names, then adds
/// every task or none.
@MainActor
struct CaptureBatchSaver {
    let projects: any ProjectRepositoryProtocol
    let manageTags: ManageTagsUseCase
    let createTask: CreateTaskDefinitionUseCase

    func save(_ entries: [CaptureBatchEntry]) async throws -> (receipt: TaskBatchCreateReceipt, message: String) {
        let known: [Project] = try await withCheckedThrowingContinuation { continuation in
            projects.fetchAllProjects { continuation.resume(with: $0) }
        }
        let tagIDs = try await resolveTags(named: entries.flatMap(\.parsed.tags))
        // Keep the same calendar and reference time across every reviewed
        // row, including reminders and the final receipt at midnight.
        let now = Date()
        let calendar = Calendar.current
        let requests = entries.map { $0.request(projects: known, tagIDs: tagIDs, now: now, calendar: calendar) }
        try Task.checkCancellation()
        let receipt = try await createTask.executeBatch(requests)
        return (receipt, CaptureBatchReceiptText.message(for: requests, now: now, calendar: calendar))
    }

    private func resolveTags(named names: [String]) async throws -> [String: UUID] {
        guard names.isEmpty == false else { return [:] }
        let known: [TagDefinition] = try await withCheckedThrowingContinuation { continuation in
            manageTags.list { continuation.resume(with: $0) }
        }
        var ids = Dictionary(known.map { ($0.name.lowercased(), $0.id) }, uniquingKeysWith: { first, _ in first })
        for name in names where ids[name.lowercased()] == nil {
            let tag: TagDefinition = try await withCheckedThrowingContinuation { continuation in
                manageTags.create(name: name, color: nil, icon: nil) { continuation.resume(with: $0) }
            }
            ids[name.lowercased()] = tag.id
        }
        return ids
    }
}


/// The transient composer and a relaunched Plan use the same receipt.
/// Repeating batches are excluded because the receipt cannot prove ownership
/// of the generated occurrences. Never fall back to a series deletion.
@MainActor
enum CaptureBatchUndo {
    private struct Token: Codable {
        let workspace: UUID
        let launch: UUID
        let versions: [UUID: Date]
    }
    private static let launch = UUID()
    private static var busy = false

    static var restored: DurableReceipt? {
        guard let receipt = DurableReceiptStore.shared.latest(for: .tasks),
              let token = receipt.decodeToken(Token.self), token.launch != launch,
              token.workspace == BehaviorOccurrenceWorkspace.current else { return nil }
        return receipt
    }

    static func remember(_ batch: TaskBatchCreateReceipt, message: String) async -> Bool {
        guard let tasks = CompositionRoot.shared.taskDefinitionRepository else { return false }
        return await remember(batch, message: message, store: .shared, tasks: tasks,
                              currentWorkspace: { BehaviorOccurrenceWorkspace.current })
    }

    static func remember(
        _ batch: TaskBatchCreateReceipt, message: String, store: DurableReceiptStore,
        tasks: any TaskDefinitionRepositoryProtocol, currentWorkspace: @MainActor () -> UUID?
    ) async -> Bool {
        guard !busy, let workspace = currentWorkspace(), !batch.taskIDs.isEmpty else { return false }
        busy = true
        defer { busy = false }
        var versions = [UUID: Date]()
        for id in batch.taskIDs {
            guard let task = try? await read(id, from: tasks),
                  task.id == id, batch.insertedVersions[id].map({ $0 == task.updatedAt }) ?? true,
                  task.recurrenceSeriesID == nil, task.repeatPattern == nil,
                  !task.isComplete, task.subtasks.isEmpty, task.dependencies.isEmpty,
                  (try? await hasNoChildren(id, in: tasks)) == true else { return false }
            versions[id] = task.updatedAt
        }
        guard currentWorkspace() == workspace,
              let token = DurableReceipt.encodeToken(Token(workspace: workspace, launch: launch, versions: versions)) else { return false }
        store.add(.init(id: batch.id, source: .tasks, message: message, undoToken: token))
        return true
    }

    private static func read(_ id: UUID, from repository: any TaskDefinitionRepositoryProtocol) async throws -> TaskDefinition? {
        try await withCheckedThrowingContinuation { continuation in
            repository.fetchTaskDefinition(id: id) { continuation.resume(with: $0) }
        }
    }

    // Fetching a task alone does not hydrate its child rows. An editor
    // can save a step without advancing the parent's updatedAt.
    private static func hasNoChildren(_ id: UUID, in repository: any TaskDefinitionRepositoryProtocol) async throws -> Bool {
        let children: [TaskDefinition] = try await withCheckedThrowingContinuation { continuation in
            repository.fetchChildren(parentTaskID: id) { continuation.resume(with: $0) }
        }
        return children.isEmpty
    }

    static func undo(_ id: UUID) async throws {
        guard let tasks = CompositionRoot.shared.taskDefinitionRepository,
              let delete = CompositionRoot.shared.useCaseCoordinator?.deleteTaskDefinition else {
            throw MutationCoordinatorError.receiptNotUndoable(id)
        }
        try await undo(id, store: .shared, tasks: tasks, delete: delete,
                       currentWorkspace: { BehaviorOccurrenceWorkspace.current })
    }

    static func undo(
        _ id: UUID, store: DurableReceiptStore, tasks: any TaskDefinitionRepositoryProtocol,
        delete: DeleteTaskDefinitionUseCase, currentWorkspace: @MainActor () -> UUID?
    ) async throws {
        guard !busy, let receipt = store.latest(for: .tasks), receipt.id == id,
              let token = receipt.decodeToken(Token.self), token.workspace == currentWorkspace() else {
            throw MutationCoordinatorError.receiptNotUndoable(id)
        }
        busy = true
        defer { busy = false }
        var remaining = [UUID]()
        // Preflight the entire batch. Already absent rows can be left alone
        // when a previous Undo was interrupted between successful deletes.
        for (key, version) in token.versions {
            try Task.checkCancellation()
            guard token.workspace == currentWorkspace() else { throw MutationCoordinatorError.receiptNotUndoable(id) }
            guard let task = try await read(key, from: tasks) else { continue }
            guard task.id == key, task.updatedAt == version, !task.isComplete, task.subtasks.isEmpty,
                  task.recurrenceSeriesID == nil, task.repeatPattern == nil, task.dependencies.isEmpty,
                  try await hasNoChildren(key, in: tasks) else {
                throw MutationCoordinatorError.receiptNotUndoable(id)
            }
            remaining.append(key)
        }
        for key in remaining {
            try Task.checkCancellation()
            guard let task = try await read(key, from: tasks) else { continue }
            guard task.id == key, task.dependencies.isEmpty, try await hasNoChildren(key, in: tasks),
                  token.workspace == currentWorkspace(), task.updatedAt == token.versions[key],
                  !task.isComplete, task.subtasks.isEmpty, task.recurrenceSeriesID == nil, task.repeatPattern == nil,
                  store.latest(for: .tasks)?.id == id else {
                throw MutationCoordinatorError.receiptNotUndoable(id)
            }
            let _: Void = try await withCheckedThrowingContinuation { continuation in
                delete.execute(taskID: key, scope: .single) { continuation.resume(with: $0) }
            }
        }
        guard token.workspace == currentWorkspace(), store.latest(for: .tasks)?.id == id else {
            throw MutationCoordinatorError.receiptNotUndoable(id)
        }
        store.remove(id)
    }
}
