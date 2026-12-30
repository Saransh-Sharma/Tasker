import Foundation

/// The one answer to "which tasks are still open today": planned for the day,
/// due on it or timed on it. Home's row, Start the day and Close the day all
/// count these.
///
/// Reading only the planned day made Home say "6 left" while Close the day said
/// there was nothing. Work from earlier days has its own row and is not in here.
enum TodaysOpenTasks {
    /// `day` is any moment of the day asked about, which is not always today:
    /// after midnight the evening still belongs to the day before.
    static func all(
        in openTasks: [PlanningTaskSummary],
        on day: Date,
        calendar: Calendar = .current
    ) -> [PlanningTaskSummary] {
        HomeTaskAgendaProjection.build(tasks: openTasks, selectedDate: day, now: day, calendar: calendar).dueTasks
    }

    /// Unplanned Someday deadlines persist across midnight without becoming
    /// work for the new day or entering a batch action for the previous day.
    static func unplannedDeadlines(
        in openTasks: [PlanningTaskSummary],
        through day: Date,
        calendar: Calendar = .current
    ) -> [PlanningTaskSummary] {
        HomeTaskAgendaProjection.build(tasks: openTasks, selectedDate: day, now: day, calendar: calendar)
            .unplannedDeadlines
    }

    /// Must-do tasks first; otherwise the order Home lists them in.
    static func mustDoFirst(_ tasks: [PlanningTaskSummary]) -> [PlanningTaskSummary] {
        tasks.filter { $0.metadata.commitmentLevel == .mustDo }
            + tasks.filter { $0.metadata.commitmentLevel != .mustDo }
    }
}
