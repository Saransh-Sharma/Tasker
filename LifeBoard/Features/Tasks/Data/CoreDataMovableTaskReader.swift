import CoreData
import Foundation

/// Reads on a fresh background context: the view context can still hold the row
/// as it was before the last receipt was applied.
final class CoreDataMovableTaskReader: MovableTaskReading, @unchecked Sendable {
    private let container: NSPersistentContainer
    private let planning: any PlanningRepository

    init(container: NSPersistentContainer, planning: any PlanningRepository) {
        self.container = container
        self.planning = planning
    }

    func movableTasks(ids: [UUID]) async throws -> [MovableTask] {
        guard ids.isEmpty == false else { return [] }
        let metadata = Dictionary(
            try await planning.fetchTaskMetadata(taskIDs: Set(ids)).map { ($0.taskID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let context = container.newBackgroundContext()
        return try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(entityName: "TaskDefinition")
            request.predicate = NSPredicate(format: "id IN %@", ids)
            var found: [UUID: MovableTask] = [:]
            for object in try context.fetch(request) {
                guard let id = object.value(forKey: "id") as? UUID else { continue }
                found[id] = MovableTask(
                    planning: metadata[id] ?? PlanningTaskMetadata(taskID: id),
                    state: TaskMoveState(object),
                    estimatedDuration: (object.value(forKey: "estimatedDuration") as? NSNumber)?.doubleValue,
                    isComplete: (object.value(forKey: "isComplete") as? NSNumber)?.boolValue ?? false
                )
            }
            return try ids.map { id in
                guard let task = found[id] else { throw PlanningPersistenceError.taskNotFound(id) }
                return task
            }
        }
    }
}

extension TaskMoveState {
    init(_ object: NSManagedObject) {
        self.init(
            dueDate: object.value(forKey: "dueDate") as? Date,
            scheduledStartAt: object.value(forKey: "scheduledStartAt") as? Date,
            scheduledEndAt: object.value(forKey: "scheduledEndAt") as? Date,
            isAllDay: (object.value(forKey: "isAllDay") as? NSNumber)?.boolValue ?? false,
            moveCount: (object.value(forKey: "replanCount") as? NSNumber)?.intValue ?? 0
        )
    }

    /// Called by `CoreDataPlanningRepository` when it applies or undoes a
    /// receipt holding `PlanMutation.setTaskMoveState`. The planning metadata in
    /// the same batch stamps `updatedAt`.
    func write(taskID: UUID, in context: NSManagedObjectContext) throws {
        let request = NSFetchRequest<NSManagedObject>(entityName: "TaskDefinition")
        request.predicate = NSPredicate(format: "id == %@", taskID as CVarArg)
        request.fetchLimit = 1
        guard let task = try context.fetch(request).first else { throw PlanningPersistenceError.taskNotFound(taskID) }
        task.setValue(dueDate, forKey: "dueDate")
        task.setValue(scheduledStartAt, forKey: "scheduledStartAt")
        task.setValue(scheduledEndAt, forKey: "scheduledEndAt")
        task.setValue(isAllDay, forKey: "isAllDay")
        task.setValue(Int32(clamping: moveCount), forKey: "replanCount")
    }
}
