import Foundation

struct HomeTaskAgendaProjection: Equatable, Sendable {
    let selectedDate: Date
    let overdueTasks: [PlanningTaskSummary]
    let dueTasks: [PlanningTaskSummary]
    /// Observed separately from work. A Someday change alone must invalidate Home.
    var unplannedDeadlines: [PlanningTaskSummary] = []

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
        let isFromEarlier = FromEarlier.includes(task, now: dayStart, calendar: calendar)
        // Today, "from earlier" is its own row, so it is settled before the day's list.
        if isToday, isFromEarlier { return .overdue }
        let planned = task.metadata.planningDay?.startDate(calendar: calendar)
        // Moved to a later day on purpose, so it has left this one.
        if let planned, planned >= dayEnd { return nil }
        let days = [task.dueDate, planned, task.scheduledStartAt].compactMap { $0 }
        if days.contains(where: { $0 >= dayStart && $0 < dayEnd }) { return .day }
        return isFromEarlier ? .overdue : nil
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
        var deadlines: [PlanningTaskSummary] = []

        for task in tasks {
            guard task.dueDate != nil || task.metadata.planningDay != nil || task.scheduledStartAt != nil,
                  task.metadata.unscheduledDisposition.isVisibleInHomeTaskAgenda,
                  seenTaskIDs.insert(task.id).inserted else { continue }
            if task.metadata.unscheduledDisposition == .someday,
               PlanDayProjectionInputs.effectivePlanningDay(for: task, calendar: calendar) == nil {
                if let deadline = task.dueDate, deadline < dayEnd { deadlines.append(task) }
                continue
            }
            switch placement(of: task, dayStart: dayStart, dayEnd: dayEnd, isToday: isToday, calendar: calendar) {
            case .overdue: overdue.append(task)
            case .day: due.append(task)
            case nil: continue
            }
        }

        return HomeTaskAgendaProjection(
            selectedDate: dayStart,
            overdueTasks: overdue.sorted(by: taskOrder),
            dueTasks: due.sorted(by: taskOrder),
            unplannedDeadlines: deadlines.sorted(by: taskOrder)
        )
    }

    static func taskOrder(_ lhs: PlanningTaskSummary, _ rhs: PlanningTaskSummary) -> Bool {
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

/// A short, in-memory stack of real receipts. A button stays bound to its
/// own write through refreshes, even when two tasks have identical titles.
struct HomeCompletionHistory {
    struct Row {
        let receiptID: UUID
        let task: PlanningTaskSummary
    }

    private var rows: [Row] = []
    var latest: Row? { rows.last }

    mutating func update(_ task: PlanningTaskSummary, receiptID: UUID, isComplete: Bool) {
        rows.removeAll { $0.task.id == task.id }
        if isComplete { rows.append(Row(receiptID: receiptID, task: task)) }
        if rows.count > 8 { rows.removeFirst() }
    }

    func task(for receiptID: UUID) -> PlanningTaskSummary? {
        rows.first { $0.receiptID == receiptID }?.task
    }

    mutating func reversed(_ receiptID: UUID) {
        rows.removeAll { $0.receiptID == receiptID }
    }
}
