import Foundation

public final class RescheduleTaskDefinitionUseCase: @unchecked Sendable {
    private enum RescheduleTaskError: LocalizedError {
        case taskNotFound(UUID)

        var errorDescription: String? {
            switch self {
            case .taskNotFound:
                return String(localized: "Couldn’t find that task.")
            }
        }
    }

    private let updateTaskDefinition: UpdateTaskDefinitionUseCase
    private let repository: TaskDefinitionRepositoryProtocol

    /// Initializes a new instance.
    public init(
        updateTaskDefinition: UpdateTaskDefinitionUseCase,
        repository: TaskDefinitionRepositoryProtocol
    ) {
        self.updateTaskDefinition = updateTaskDefinition
        self.repository = repository
    }

    /// Initializes a new instance.
    public convenience init(
        repository: TaskDefinitionRepositoryProtocol,
        taskTagLinkRepository: TaskTagLinkRepositoryProtocol? = nil,
        taskDependencyRepository: TaskDependencyRepositoryProtocol? = nil
    ) {
        self.init(
            updateTaskDefinition: UpdateTaskDefinitionUseCase(
                repository: repository,
                taskTagLinkRepository: taskTagLinkRepository,
                taskDependencyRepository: taskDependencyRepository
            ),
            repository: repository
        )
    }

    /// Executes execute.
    public func execute(
        taskID: UUID,
        newDate: Date?,
        completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void
    ) {
        repository.fetchTaskDefinition(id: taskID) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let task):
                guard let task else {
                    completion(.failure(RescheduleTaskError.taskNotFound(taskID)))
                    return
                }
                let schedule = TaskScheduleNormalizer.normalize(
                    deadlineDate: newDate,
                    existingScheduledStartAt: task.scheduledStartAt,
                    existingScheduledEndAt: task.scheduledEndAt,
                    estimatedDuration: task.estimatedDuration,
                    preserveExistingDuration: true,
                    allDayIntent: task.isAllDay ? true : nil
                )
                let deadline = schedule.dueDate.flatMap { TaskScheduleNormalizer.deadline(task.dueDate, afterMovingTo: $0) }
                let request = UpdateTaskDefinitionRequest(
                    id: taskID,
                    dueDate: deadline,
                    clearDueDate: newDate == nil,
                    plannedDate: newDate,
                    clearPlannedDate: newDate == nil,
                    scheduledStartAt: schedule.scheduledStartAt,
                    clearScheduledStartAt: schedule.clearScheduledStartAt,
                    scheduledEndAt: schedule.scheduledEndAt,
                    clearScheduledEndAt: schedule.clearScheduledEndAt,
                    isAllDay: schedule.isAllDay,
                    updatedAt: Date()
                )
                self.updateTaskDefinition.execute(request: request, completion: completion)
            }
        }
    }
}
