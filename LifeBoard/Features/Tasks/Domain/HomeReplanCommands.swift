import Foundation

/// What Home's replan asks the change pipeline to do. The day, the time, the
/// deadline and the time blocks go through the pipeline's move commands; a
/// snapshot only ever carries what a move does not. One run, one Undo.
enum HomeReplanCommands {
    static func place(_ task: TaskDefinition, at start: Date, duration: TimeInterval) -> [AssistantCommand] {
        [.updateTaskSchedule(
            taskID: task.id,
            scheduledStartAt: start,
            scheduledEndAt: start.addingTimeInterval(duration),
            // The slot is this placement's; the estimate is the task's own.
            estimatedDuration: task.estimatedDuration,
            dueDate: nil
        )]
    }

    /// Dropped on the all-day lane, so an old clock time does not come along.
    static func placeAllDay(_ task: TaskDefinition, on day: Date) -> [AssistantCommand] {
        var untimed = task
        untimed.scheduledStartAt = nil
        untimed.scheduledEndAt = nil
        untimed.isAllDay = true
        let move = AssistantCommand.deferTask(taskID: task.id, targetDate: day, reason: .needsReview)
        return untimed == task ? [move] : [.restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: untimed)), move]
    }

    static func moveToInbox(_ task: TaskDefinition) -> [AssistantCommand] {
        var filed = task
        filed.type = .inbox
        let drop = AssistantCommand.dropTaskFromToday(taskID: task.id, destination: .inbox, reason: "")
        return filed == task ? [drop] : [.restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: filed)), drop]
    }
}
