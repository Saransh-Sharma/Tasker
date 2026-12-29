import Foundation
import LifeBoardContracts

/// What an intent added. Its Undo removes this and nothing else.
enum IntentCaptureID: Hashable, Sendable {
    case task(UUID)
    /// Still in the Inbox queue, waiting for review.
    case pending(UUID)

    init?(rawValue: String) {
        let parts = rawValue.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]) else { return nil }
        switch parts[0] {
        case "task": self = .task(id)
        case "pending": self = .pending(id)
        default: return nil
        }
    }

    var rawValue: String {
        switch self {
        case .task(let id): "task:\(id.uuidString)"
        case .pending(let id): "pending:\(id.uuidString)"
        }
    }
}

struct IntentCaptureReceipt: Equatable, Sendable {
    let id: IntentCaptureID
    let message: String
}

/// Adds a task without opening the app, reading and saving it the way the
/// composer does.
@MainActor
struct IntentCapture {
    struct Store {
        let tasks: any TaskDefinitionRepositoryProtocol
        let projects: any ProjectRepositoryProtocol
        let manageTags: ManageTagsUseCase
        let createTask: CreateTaskDefinitionUseCase
        let deleteTask: DeleteTaskDefinitionUseCase
    }

    /// Nil when the app's data did not open.
    let store: Store?
    let queue: InboxCaptureQueueAccess

    /// Saves the task and says what was saved.
    ///
    /// What cannot be read in full, or cannot be stored now, waits in the Inbox:
    /// there is no screen here to correct it on, and the words must not be lost.
    func save(_ text: String, details: String?, now: Date = Date()) async throws -> IntentCaptureReceipt {
        let parsed = TaskCaptureParser.parse(text, now: now)
        guard let store, CaptureGap.gaps(in: text, parsed: parsed).isEmpty else {
            return try wait(text, details: details, now: now)
        }
        do {
            return try await add(CaptureBatchEntry(rawText: text, parsed: parsed), details: details, to: store, now: now)
        } catch let error as TaskBatchCreateError {
            // Part of it may be stored, so a second copy must not be queued.
            throw error
        } catch {
            return try wait(text, details: details, now: now)
        }
    }

    /// Takes back one capture. A repeating task goes with its copies.
    func undo(_ id: IntentCaptureID) async throws {
        switch id {
        case .pending(let captureID):
            try queue.remove([captureID])
        case .task(let taskID):
            guard let store else { throw ShortcutRuntimeError.unavailable }
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                store.deleteTask.execute(taskID: taskID, scope: .series) { continuation.resume(with: $0) }
            }
        }
    }

    /// True when it cannot be told, so Undo stays on offer.
    func isStillSaved(_ id: IntentCaptureID) async -> Bool {
        switch id {
        case .pending(let captureID):
            return queue.read().contains { $0.id == captureID }
        case .task(let taskID):
            guard let store else { return true }
            let result: Result<TaskDefinition?, Error> = await withCheckedContinuation { continuation in
                store.tasks.fetchTaskDefinition(id: taskID) { continuation.resume(returning: $0) }
            }
            guard case .success(let task) = result else { return true }
            return task != nil
        }
    }

    // MARK: Saving

    private func add(
        _ entry: CaptureBatchEntry, details: String?, to store: Store, now: Date
    ) async throws -> IntentCaptureReceipt {
        let projects: [Project] = try await withCheckedThrowingContinuation { continuation in
            store.projects.fetchAllProjects { continuation.resume(with: $0) }
        }
        let tagIDs = try await resolveTags(named: entry.parsed.tags, using: store.manageTags)
        var request = entry.request(projects: projects, tagIDs: tagIDs, now: now)
        request.details = details

        let saved = try await store.createTask.executeBatch([request])
        guard let taskID = saved.taskIDs.first else { throw TaskBatchCreateError.empty }
        if request.alertReminderTime != nil {
            NotificationCenter.default.post(name: .lifeboardReminderSaved, object: nil)
        }
        return IntentCaptureReceipt(id: .task(taskID), message: QuickCaptureSavePolicy.receiptMessage(
            title: request.title,
            scheduledStartAt: request.scheduledStartAt,
            dueDate: request.plannedDate,
            deadline: request.dueDate,
            repeats: request.repeatPattern,
            reminderAt: request.alertReminderTime,
            now: now
        ))
    }

    private func wait(_ text: String, details: String?, now: Date) throws -> IntentCaptureReceipt {
        let capture = PendingCapture(rawText: text, createdAt: now, source: "siri", notes: details)
        try queue.restore([capture])
        return IntentCaptureReceipt(
            id: .pending(capture.id),
            message: QuickCaptureSavePolicy.receiptMessage(title: text, scheduledStartAt: nil, dueDate: nil, now: now)
        )
    }

    private func resolveTags(named names: [String], using manageTags: ManageTagsUseCase) async throws -> [String: UUID] {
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

extension IntentCapture {
    /// Over the store the running app has open, so its screens see the change.
    /// The system gives an intent about half a minute.
    static func whenReady(timeout: Duration = .seconds(10)) async -> IntentCapture {
        let queue = InboxCaptureQueueAccess()
        guard await AppDelegate.readyWritableContainer(timeout: timeout) != nil else {
            return IntentCapture(store: nil, queue: queue)
        }
        let root = CompositionRoot.shared
        guard root.isConfiguredForRuntime, let tasks = root.taskDefinitionRepository,
              let projects = root.projectRepository, let useCases = root.useCaseCoordinator else {
            return IntentCapture(store: nil, queue: queue)
        }
        return IntentCapture(
            store: Store(
                tasks: tasks,
                projects: projects,
                manageTags: useCases.manageTags,
                createTask: useCases.createTaskDefinition,
                deleteTask: useCases.deleteTaskDefinition
            ),
            queue: queue
        )
    }
}
