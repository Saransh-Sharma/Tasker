import Foundation

/// What a one-tap "Start focus" in Plan runs with. It goes through the same
/// `HomeStartFocusAction` as Home's Now card; Plan's root supplies it.
enum PlanQuickFocus {
    static let defaultDuration: TimeInterval = 25 * 60

    /// A task runs for its estimate.
    static func hint(for task: PlanningTaskSummary) -> HomeStartFocusAction.Hint {
        .init(timeBlockID: nil, duration: length(task.estimatedDuration))
    }

    /// A block already has a length on the day, so it runs for that.
    static func hint(for block: InternalTimeBlock) -> HomeStartFocusAction.Hint {
        .init(timeBlockID: block.id, duration: length(block.duration))
    }

    static func setup(for task: PlanningTaskSummary) -> FocusSetupContext {
        FocusSetupContext(
            taskID: task.id,
            timeBlockID: nil,
            title: task.title,
            suggestedDuration: length(task.estimatedDuration),
            subtaskID: nil
        )
    }

    static func setup(for block: InternalTimeBlock) -> FocusSetupContext {
        FocusSetupContext(
            taskID: block.taskID,
            timeBlockID: block.id,
            title: block.title,
            suggestedDuration: length(block.duration),
            subtaskID: nil
        )
    }

    private static func length(_ duration: TimeInterval?) -> TimeInterval {
        guard let duration, duration > 0 else { return defaultDuration }
        return duration
    }
}
