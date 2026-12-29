import Foundation
import LifeBoardContracts
import LifeBoardDomain

/// The day as a widget snapshot lists it, by the rules Home's own cards use:
/// `FromEarlier` for older work, Home's agenda for today, `NowSelector` for the
/// task that leads.
struct WidgetDayLists {
    let earlier: [TaskDefinition]
    let today: [TaskDefinition]
    /// The task Home's Now card would offer. `nil` when today holds none.
    let lead: TaskDefinition?

    /// - Parameter plans: every open task's plan; empty when it cannot be read,
    ///   which leaves the stored dates to decide.
    init(openTasks: [TaskDefinition], plans: [PlanningTaskSummary], now: Date, calendar: Calendar = .current) {
        let planByID = Dictionary(plans.map { ($0.id, $0.metadata) }, uniquingKeysWith: { first, _ in first })
        let agenda = HomeTaskAgendaProjection.build(tasks: plans, selectedDate: now, now: now, calendar: calendar)
        let listed = Set(agenda.dueTasks.map(\.id))
        let pool = NowTaskPool.today(in: plans, now: now, calendar: calendar)
        let leadID = NowSelector.leadTask(in: pool.ready, calendar: calendar)?.id

        earlier = openTasks.filter { FromEarlier.includes($0, plan: planByID[$0.id], now: now, calendar: calendar) }
        today = openTasks.filter { task in
            if planByID[task.id] != nil { return listed.contains(task.id) }
            return task.dueDate.map { calendar.isDate($0, inSameDayAs: now) } ?? false
        }
        lead = openTasks.first { $0.id == leadID }
    }

    /// `tasks` with the lead first, and only once.
    func leading(_ tasks: [TaskDefinition]) -> [TaskDefinition] {
        guard let lead else { return tasks }
        return [lead] + tasks.filter { $0.id != lead.id }
    }
}
