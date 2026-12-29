import CoreData
import Foundation

/// Writes a task's focused time in the same save as the session that ended.
enum FocusTimeRollup {
    static func save(_ session: FocusSessionV2, in context: NSManagedObjectContext) throws {
        if session.state == .ended, let taskID = session.taskID {
            try refresh(taskID: taskID, in: context)
        }
        if context.hasChanges { try context.save() }
    }

    /// Sums the task's ended sessions again, unsaved changes included. The task
    /// is touched only when the total differs, so a replay writes nothing.
    static func refresh(taskID: UUID, in context: NSManagedObjectContext) throws {
        let taskRequest = NSFetchRequest<NSManagedObject>(entityName: "TaskDefinition")
        taskRequest.predicate = NSPredicate(format: "id == %@", taskID as CVarArg)
        taskRequest.fetchLimit = 1
        guard let task = try context.fetch(taskRequest).first else { return }

        let sessionRequest = NSFetchRequest<NSManagedObject>(entityName: "FocusSession")
        sessionRequest.predicate = NSPredicate(format: "taskID == %@", taskID as CVarArg)
        let total = TaskFocusTime.total(for: taskID, in: try context.fetch(sessionRequest).compactMap(session))

        let stored = (task.value(forKey: "actualDuration") as? NSNumber)?.doubleValue ?? 0
        guard abs(stored - total) >= 0.5 else { return }
        // The task mapper reads zero as "no time".
        task.setValue(total, forKey: "actualDuration")
        task.setValue(Date(), forKey: "updatedAt")
    }

    /// Only what the sum needs. A row from before states were stored has ended.
    private static func session(_ object: NSManagedObject) -> FocusSessionV2? {
        guard let id = object.value(forKey: "id") as? UUID,
              let startedAt = object.value(forKey: "startedAt") as? Date else { return nil }
        return FocusSessionV2(
            id: id,
            taskID: object.value(forKey: "taskID") as? UUID,
            targetDuration: 0,
            state: (object.value(forKey: "stateRaw") as? String).flatMap(FocusSessionState.init(rawValue:)) ?? .ended,
            startedAt: startedAt,
            endedAt: object.value(forKey: "endedAt") as? Date,
            accumulatedPauseDuration: (object.value(forKey: "accumulatedPauseDuration") as? NSNumber)?.doubleValue ?? 0
        )
    }
}
