import Foundation
import LifeBoardDomain

/// What the task list needs to know about the Now card above it, so the two
/// never say the same thing twice.
struct HomeNowCardContext: Equatable {
    /// No Now card on screen: the list shows everything itself.
    static let hidden = HomeNowCardContext()

    var taskID: UUID?
    var saysNothingPlanned = false

    init() {}

    init(now: HomeNow?, presentation: HomeNowPresentation, isShown: Bool) {
        // Low Energy's small step names a suggestion, not this task.
        guard isShown, let now, presentation.lead == .focusWidget else { return }
        taskID = now.taskID
        if case .nothingPlanned = now.choice { saysNothingPlanned = true }
    }
}

/// The rows of Home's task card.
enum HomeTaskList {
    /// The day's own tasks. Work from earlier has a row of its own, and today's
    /// Now task is in the card above.
    static func rows(
        in agenda: HomeTaskAgendaProjection,
        nowTaskID: UUID?,
        today: Date,
        calendar: Calendar = .current
    ) -> [PlanningTaskSummary] {
        guard let nowTaskID, calendar.isDate(agenda.selectedDate, inSameDayAs: today) else { return agenda.dueTasks }
        return agenda.dueTasks.filter { $0.id != nowTaskID }
    }
}
