import Foundation
import LifeBoardDomain

/// What an assistant change does to the day a task is planned for.
enum AssistantPlanChange {
    case keep
    /// To a day, or to none.
    case move(Date?)
}

extension AssistantActionPipelineUseCase {
    /// Saves the task, then its planned day, which `TaskDefinition` does not
    /// carry. "Move it to Friday" used to change the deadline alone, and the
    /// old plan kept the task on today.
    func updateTaskAsync(_ task: TaskDefinition, plan: AssistantPlanChange) async throws -> TaskDefinition {
        let updated = try await updateTaskAsync(task)
        guard case .move(let date) = plan else { return updated }
        return try await withCheckedThrowingContinuation { continuation in
            taskRepository.update(
                request: UpdateTaskDefinitionRequest(id: task.id, plannedDate: date, clearPlannedDate: date == nil)
            ) { continuation.resume(with: $0) }
        }
    }
}
