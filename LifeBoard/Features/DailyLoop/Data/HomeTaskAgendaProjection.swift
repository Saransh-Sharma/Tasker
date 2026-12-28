import Foundation

struct HomeTaskAgendaProjection: Equatable, Sendable {
    let selectedDate: Date
    let overdueTasks: [PlanningTaskSummary]
    let dueTasks: [PlanningTaskSummary]

    var tasks: [PlanningTaskSummary] { overdueTasks + dueTasks }

    private enum Placement { case overdue, day }

    /// The planned day decides where a task shows; the deadline still counts
    /// once it arrives. Listing deadlines alone hid "Buy milk today" from Home
    /// and made "Move to tomorrow" rewrite real deadlines to have any effect.
    private static func placement(
        of task: PlanningTaskSummary,
        dayStart: Date,
        dayEnd: Date,
        isToday: Bool,
        calendar: Calendar
    ) -> Placement? {
        let planned = task.metadata.planningDay?.startDate(calendar: calendar)
        // Moved to a later day on purpose, so it has left this one.
        if let planned, planned >= dayEnd { return nil }
        if let due = task.dueDate, due >= dayStart, due < dayEnd { return .day }
        if let planned, planned >= dayStart { return .day }
        // Set aside on purpose: its old deadline no longer calls it back.
        if task.metadata.unscheduledDisposition == .someday { return nil }
        if let due = task.dueDate, due < dayStart { return .overdue }
        // Planned for an earlier day and still open: it comes along to today.
        return planned != nil && isToday ? .day : nil
    }

    static func build(
        tasks: [PlanningTaskSummary],
        selectedDate: Date,
        now: Date = HomeReferenceClock.now,
        calendar: Calendar = .current
    ) -> HomeTaskAgendaProjection {
        let dayStart = calendar.startOfDay(for: selectedDate)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)
            ?? dayStart.addingTimeInterval(24 * 60 * 60)
        let isToday = calendar.isDate(now, inSameDayAs: selectedDate)
        var seenTaskIDs: Set<UUID> = []
        var overdue: [PlanningTaskSummary] = []
        var due: [PlanningTaskSummary] = []

        for task in tasks {
            guard task.dueDate != nil || task.metadata.planningDay != nil,
                  task.metadata.unscheduledDisposition.isVisibleInHomeTaskAgenda,
                  seenTaskIDs.insert(task.id).inserted else { continue }
            switch placement(of: task, dayStart: dayStart, dayEnd: dayEnd, isToday: isToday, calendar: calendar) {
            case .overdue: overdue.append(task)
            case .day: due.append(task)
            case nil: continue
            }
        }

        return HomeTaskAgendaProjection(
            selectedDate: dayStart,
            overdueTasks: overdue.sorted(by: taskOrder),
            dueTasks: due.sorted(by: taskOrder)
        )
    }

    private static func taskOrder(_ lhs: PlanningTaskSummary, _ rhs: PlanningTaskSummary) -> Bool {
        let lhsDueDate = lhs.dueDate ?? .distantFuture
        let rhsDueDate = rhs.dueDate ?? .distantFuture
        if lhsDueDate != rhsDueDate { return lhsDueDate < rhsDueDate }

        let titleOrder = lhs.title.localizedStandardCompare(rhs.title)
        if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

private extension UnscheduledDisposition {
    var isVisibleInHomeTaskAgenda: Bool {
        switch self {
        case .inbox, .someday:
            return true
        case .archived, .deleted, .reference:
            return false
        }
    }
}
