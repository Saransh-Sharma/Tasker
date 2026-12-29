import Foundation

/// Which part of the Backlog a task belongs to.
enum PlanBacklogGrouping {
    /// What the Backlog lists, in order. `.earlier` is not a stored group: it is
    /// the open work of "This week" whose day has gone by.
    enum Section: Hashable {
        case earlier
        case group(BacklogGroup)
    }

    struct Entry: Equatable, Identifiable {
        let id: Section
        let tasks: [PlanningTaskSummary]
    }

    /// The planned day, else the deadline. Work someone put in Someday,
    /// Reference or the archive stays there whatever its deadline.
    static func groups(
        _ tasks: [PlanningTaskSummary],
        now: Date,
        calendar: Calendar
    ) -> [BacklogGroup: [PlanningTaskSummary]] {
        var groups = Dictionary(uniqueKeysWithValues: BacklogGroup.allCases.map { ($0, [PlanningTaskSummary]()) })
        for task in tasks where task.metadata.unscheduledDisposition != .deleted {
            groups[group(for: task, now: now, calendar: calendar), default: []].append(task)
        }
        return groups
    }

    static func sections(
        _ groups: [BacklogGroup: [PlanningTaskSummary]],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [Entry] {
        let today = calendar.startOfDay(for: now)
        func isEarlier(_ task: PlanningTaskSummary) -> Bool {
            listedDate(for: task, calendar: calendar).map { $0 < today } ?? false
        }
        let thisWeek = groups[.thisWeek] ?? []
        var entries = [Entry(id: .earlier, tasks: thisWeek.filter(isEarlier))]
        for group in BacklogGroup.allCases {
            let tasks = group == .thisWeek ? thisWeek.filter { isEarlier($0) == false } : groups[group] ?? []
            entries.append(Entry(id: .group(group), tasks: tasks))
        }
        return entries.filter { $0.tasks.isEmpty == false }
    }

    private static func group(for task: PlanningTaskSummary, now: Date, calendar: Calendar) -> BacklogGroup {
        switch task.metadata.availability {
        case .waiting: return .waiting
        case .paused: return .paused
        case .actionable: break
        }
        let isPlanned = PlanDayProjectionInputs.effectivePlanningDay(for: task, calendar: calendar) != nil
        if isPlanned == false {
            switch task.metadata.unscheduledDisposition {
            case .someday: return .someday
            case .reference: return .reference
            case .archived: return .archived
            case .inbox, .deleted: break
            }
        }
        guard let date = listedDate(for: task, calendar: calendar) else { return .inbox }
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
        return days < 7 ? .thisWeek : days < 14 ? .nextWeek : .later
    }

    private static func listedDate(for task: PlanningTaskSummary, calendar: Calendar) -> Date? {
        PlanDayProjectionInputs.effectivePlanningDay(for: task, calendar: calendar)?.startDate(calendar: calendar)
            ?? task.dueDate
    }
}
