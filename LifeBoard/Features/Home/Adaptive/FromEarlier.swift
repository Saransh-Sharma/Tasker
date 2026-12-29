import Foundation
import LifeBoardDomain
import UIKit

/// The one rule for "from earlier", used by Home, the widgets, Plan and Rescue:
/// an open task whose planned day, or without one its deadline, is before
/// today, and that nobody has set aside.
///
/// The planned day wins. A task moved to Friday has left the list even though
/// its old deadline has passed; one planned for Monday joins it on Tuesday even
/// though its deadline is still ahead.
enum FromEarlier {
    static func includes(
        plannedDay: Date?,
        deadline: Date?,
        isComplete: Bool = false,
        isSetAside: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard isComplete == false, isSetAside == false, let day = plannedDay ?? deadline else { return false }
        return day < calendar.startOfDay(for: now)
    }

    /// Someday, let go, reference, waiting and paused all count as decided.
    static func isSetAside(_ plan: PlanningTaskMetadata) -> Bool {
        plan.availability != .actionable || plan.unscheduledDisposition != .inbox
    }

    static func includes(_ task: PlanningTaskSummary, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        includes(
            // A task that only has a start time is planned for that day.
            plannedDay: PlanDayProjectionInputs.effectivePlanningDay(for: task, calendar: calendar)?
                .startDate(calendar: calendar),
            deadline: task.dueDate,
            isSetAside: isSetAside(task.metadata),
            now: now,
            calendar: calendar
        )
    }

    /// For surfaces that hold the stored task. The planned day and "set aside"
    /// live in the plan, so pass it wherever it can be read.
    static func includes(
        _ task: TaskDefinition,
        plan: PlanningTaskMetadata?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        // A step belongs to its task and is never listed on its own.
        guard task.parentTaskID == nil else { return false }
        return includes(
            plannedDay: plan?.planningDay?.startDate(calendar: calendar) ?? task.scheduledStartAt,
            deadline: task.dueDate,
            isComplete: task.isComplete,
            isSetAside: plan.map(isSetAside) ?? false,
            now: now,
            calendar: calendar
        )
    }

    static func tasks(
        in tasks: [PlanningTaskSummary],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [PlanningTaskSummary] {
        tasks.filter { includes($0, now: now, calendar: calendar) }
    }

    static func count(_ tasks: [PlanningTaskSummary], now: Date = Date(), calendar: Calendar = .current) -> Int {
        self.tasks(in: tasks, now: now, calendar: calendar).count
    }

    /// Every open task with its plan, for a surface with no planning store of
    /// its own. `nil` when the plan cannot be read.
    @MainActor
    static func openPlans() async -> [PlanningTaskSummary]? {
        guard let container = (UIApplication.shared.delegate as? AppDelegate)?.persistentContainer else { return nil }
        return try? await CoreDataPlanningRepository(container: container).fetchPlanningTasks(includeCompleted: false)
    }
}

extension HomeLifeOSProjectionStore {
    /// Always about today, whichever day the task card shows.
    var tasksFromEarlier: [PlanningTaskSummary] {
        // The agenda is the observed value; `planningTasks` is not.
        _ = taskAgenda
        return FromEarlier.tasks(in: planningTasks, now: presentationDate)
    }
}
