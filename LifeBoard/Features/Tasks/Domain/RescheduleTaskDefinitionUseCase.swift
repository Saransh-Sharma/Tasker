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
    /// Set by `UseCaseCoordinator.routeMoves(container:)`.
    var moveTasks: MoveTaskUseCase?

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
                if let moveTasks = self.moveTasks {
                    self.move(task, to: newDate, using: moveTasks, completion: completion)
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
                let deadline = schedule.dueDate.map { TaskScheduleNormalizer.deadline(task.dueDate, afterMovingTo: $0) }
                    ?? Self.deadlineLeft(after: task.dueDate)
                let request = UpdateTaskDefinitionRequest(
                    id: taskID,
                    dueDate: deadline,
                    clearDueDate: newDate == nil && deadline == nil,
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

    /// Several tasks to one day, as one change with one receipt. Reports how
    /// many moved.
    func execute(
        taskIDs: [UUID],
        newDate: Date,
        completion: @escaping @Sendable (Result<Int, Error>) -> Void
    ) {
        _Concurrency.Task {
            do {
                if let moveTasks {
                    let result = try await moveTasks.move(taskIDs: taskIDs, to: .day(newDate), settlesInPlace: true)
                    completion(.success(result.taskIDs.count))
                    return
                }
                for id in taskIDs {
                    let _: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
                        execute(taskID: id, newDate: newDate) { continuation.resume(with: $0) }
                    }
                }
                completion(.success(taskIDs.count))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// One planning receipt per call, so the change can be undone.
    private func move(
        _ task: TaskDefinition,
        to newDate: Date?,
        using moveTasks: MoveTaskUseCase,
        completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void
    ) {
        _Concurrency.Task {
            do {
                if let newDate {
                    let isDay = task.isAllDay || TaskScheduleNormalizer.isDateOnly(newDate)
                    _ = try await moveTasks.move(
                        taskIDs: [task.id],
                        to: isDay ? .day(newDate) : .laterToday(start: newDate),
                        settlesInPlace: true
                    )
                } else {
                    _ = try await moveTasks.perform(.unschedule, taskIDs: [task.id])
                }
                let stored = try await moveTasks.tasks(ids: [task.id]).first
                completion(.success(stored.map(task.moved(to:)) ?? task))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Taking the day away clears a deadline that has arrived and keeps one
    /// still ahead.
    private static func deadlineLeft(after deadline: Date?) -> Date? {
        TaskMoveRule(now: Date(), calendar: .current).hasArrived(deadline) ? nil : deadline
    }
}
