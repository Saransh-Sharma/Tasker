import Foundation
import LifeBoardDomain

/// One step of the task a session is on.
struct FocusStep: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    var isDone: Bool
}

/// What the focus screen may do to the task it is on. The shell injects it,
/// because files under Features/ may not reach for the composition root.
struct FocusTaskCapability: Sendable {
    private let completeTask: CompleteTaskDefinitionUseCase
    private let tasks: any TaskDefinitionRepositoryProtocol

    init(completeTask: CompleteTaskDefinitionUseCase, tasks: any TaskDefinitionRepositoryProtocol) {
        self.completeTask = completeTask
        self.tasks = tasks
    }

    /// Completes or reopens a task or one of its steps. Whether it was saved.
    func setCompletion(taskID: UUID, to isComplete: Bool) async -> Bool {
        do {
            _ = try await completeTask.setCompletionAsync(taskID: taskID, to: isComplete)
            return true
        } catch {
            logError(event: "focus_task_completion_unsaved", message: "Could not save a completion from Focus", fields: ["error": String(describing: error)])
            return false
        }
    }

    /// The task's steps in the order they were added; none if they can't be read.
    func steps(of taskID: UUID) async -> [FocusStep] {
        do {
            let children: [TaskDefinition] = try await withCheckedThrowingContinuation { continuation in
                tasks.fetchChildren(parentTaskID: taskID) { continuation.resume(with: $0) }
            }
            return children
                .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
                .map { FocusStep(id: $0.id, title: $0.title, isDone: $0.isComplete) }
        } catch {
            logError(event: "focus_steps_unread", message: "Could not read a task's steps for Focus", fields: ["error": String(describing: error)])
            return []
        }
    }
}
