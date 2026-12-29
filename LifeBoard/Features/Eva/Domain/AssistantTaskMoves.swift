import Foundation
import LifeBoardDomain

struct AssistantMoveOutcome: Sendable {
    let task: TaskDefinition
    /// The planning receipt that undoes the move; `nil` when nothing moved.
    let receiptID: UUID?
}

/// Eva's defer, schedule and drop, through the one way a task moves: a deadline
/// still ahead stays, one that has arrived goes along. The pipeline used to
/// write the new date over every deadline.
extension AssistantActionPipelineUseCase {
    func applyMove(_ command: AssistantCommand, to task: TaskDefinition) async throws -> AssistantMoveOutcome {
        try validateSchedule(command, of: task)
        let now = Date()
        guard let moveTasks else {
            return AssistantMoveOutcome(task: try await writeMove(command, to: task, now: now), receiptID: nil)
        }
        let result = try await move(command, taskID: task.id, using: moveTasks, now: now)
        do {
            let stored = try await moveTasks.tasks(ids: [task.id]).first
            let moved = stored.map(task.moved(to:)) ?? task
            var finished = moved
            finish(&finished, after: command, original: task, now: now)
            guard finished != moved else {
                return AssistantMoveOutcome(task: moved, receiptID: result.receiptID)
            }
            finished.updatedAt = now
            try await save(finished, changedFrom: moved)
            return AssistantMoveOutcome(task: finished, receiptID: result.receiptID)
        } catch {
            // Half a change would have no Undo of its own.
            try? await moveTasks.undo(result)
            throw error
        }
    }

    /// Only what `finish` changed. Writing the whole row again could bring back
    /// a day or a deadline the move has just replaced.
    private func save(_ task: TaskDefinition, changedFrom moved: TaskDefinition) async throws {
        var request = UpdateTaskDefinitionRequest(id: task.id, updatedAt: task.updatedAt)
        if task.projectID != moved.projectID { request.projectID = task.projectID }
        if task.planningBucket != moved.planningBucket { request.planningBucket = task.planningBucket }
        if task.deferredCount != moved.deferredCount { request.deferredCount = task.deferredCount }
        if task.dueDate != moved.dueDate { request.dueDate = task.dueDate }
        if task.scheduledEndAt != moved.scheduledEndAt { request.scheduledEndAt = task.scheduledEndAt }
        if task.estimatedDuration != moved.estimatedDuration { request.estimatedDuration = task.estimatedDuration }
        if task.isAllDay != moved.isAllDay { request.isAllDay = task.isAllDay }
        let change = request
        let _: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            taskRepository.update(request: change) { continuation.resume(with: $0) }
        }
    }

    /// Puts back the day, the deadline and the time blocks of one move. The
    /// snapshot in the same undo plan then restores the rest of the row.
    func undoMove(receiptID: UUID) async throws {
        try await moveTasks?.undo(MoveResult(receiptID: receiptID, receiptText: nil, taskIDs: []))
    }

    private func move(
        _ command: AssistantCommand,
        taskID: UUID,
        using moves: MoveTaskUseCase,
        now: Date
    ) async throws -> MoveResult {
        switch command {
        case .deferTask(_, let targetDate, _):
            return try await moves.move(taskIDs: [taskID], to: .day(targetDate), settlesInPlace: true, now: now)
        case .updateTaskSchedule(_, let start?, _, _, _):
            return try await moves.move(taskIDs: [taskID], to: .laterToday(start: start), now: now)
        case .dropTaskFromToday(_, .someday, _):
            return try await moves.move(taskIDs: [taskID], to: .someday, now: now)
        case .dropTaskFromToday:
            return try await moves.perform(.unschedule, taskIDs: [taskID], now: now)
        default:
            return .unchanged
        }
    }

    /// The parts of a command a move does not carry.
    private func finish(_ task: inout TaskDefinition, after command: AssistantCommand, original: TaskDefinition, now: Date) {
        switch command {
        case .deferTask(_, let targetDate, _):
            // Keeping a task on today is not putting it off.
            if Calendar.current.startOfDay(for: targetDate) > now {
                task.deferredCount = max(0, task.deferredCount) + 1
            }
        case .updateTaskSchedule(_, let start, let end, let estimate, let dueDate):
            if let end = newEnd(of: original, start: start, end: end) { task.scheduledEndAt = end }
            let slot = task.scheduledStartAt.flatMap { start in
                task.scheduledEndAt.map { $0.timeIntervalSince(start) }
            }
            task.estimatedDuration = estimate ?? slot ?? task.estimatedDuration
            task.isAllDay = false
            // Eva fills the deadline with the start when she only means the
            // time, so a deadline equal to the start is not a request for one.
            if let dueDate, dueDate != start { task.dueDate = dueDate }
        case .dropTaskFromToday(_, let destination, _):
            switch destination {
            case .inbox:
                task.projectID = ProjectConstants.inboxProjectID
                task.projectName = ProjectConstants.inboxProjectName
            case .later:
                task.planningBucket = .later
            case .someday:
                task.planningBucket = .someday
            }
            task.deferredCount = max(0, task.deferredCount) + 1
        default:
            break
        }
    }

    /// Without the planning store the row is all there is to write. The same
    /// deadline rule holds.
    private func writeMove(_ command: AssistantCommand, to task: TaskDefinition, now: Date) async throws -> TaskDefinition {
        var row = task
        var plan = AssistantPlanChange.keep
        switch command {
        case .deferTask(_, let targetDate, _):
            row.dueDate = TaskScheduleNormalizer.deadline(task.dueDate, afterMovingTo: targetDate, now: now)
            row.scheduledStartAt = nil
            row.scheduledEndAt = nil
            row.isAllDay = true
            row.replanCount = max(0, task.replanCount) + 1
            plan = .move(targetDate)
        case .updateTaskSchedule(_, let start, _, _, _):
            if let start {
                row.scheduledStartAt = start
                row.dueDate = TaskScheduleNormalizer.deadline(task.dueDate, afterMovingTo: start, now: now)
                row.replanCount = max(0, task.replanCount) + 1
                plan = .move(start)
            }
        case .dropTaskFromToday:
            if TaskMoveRule(now: now, calendar: .current).hasArrived(task.dueDate) { row.dueDate = nil }
            row.scheduledStartAt = nil
            row.scheduledEndAt = nil
            row.isAllDay = false
            row.replanCount = max(0, task.replanCount) + 1
            plan = .move(nil)
        default:
            return task
        }
        finish(&row, after: command, original: task, now: now)
        row.updatedAt = now
        return try await updateTaskAsync(row, plan: plan)
    }

    /// A new start alone keeps the old end on the same day, and the old length
    /// on another day.
    private func newEnd(of task: TaskDefinition, start: Date?, end: Date?) -> Date? {
        if let end { return end }
        guard let start, let oldEnd = task.scheduledEndAt else { return nil }
        if Calendar.current.isDate(oldEnd, inSameDayAs: start) { return oldEnd }
        return task.scheduledStartAt.map { start.addingTimeInterval(oldEnd.timeIntervalSince($0)) }
    }

    private func validateSchedule(_ command: AssistantCommand, of task: TaskDefinition) throws {
        guard case .updateTaskSchedule(_, let start, let end, _, _) = command,
              let newStart = start ?? task.scheduledStartAt,
              let newEnd = newEnd(of: task, start: start, end: end),
              newEnd <= newStart else { return }
        throw NSError(
            domain: "AssistantActionPipelineUseCase",
            code: 422,
            userInfo: [NSLocalizedDescriptionKey: "Scheduled task end must be after start"]
        )
    }
}
