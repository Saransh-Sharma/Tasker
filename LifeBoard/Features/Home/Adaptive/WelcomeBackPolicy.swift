import Foundation
import LifeBoardDomain

/// What Home does for someone returning after a week or more.
///
/// A long gap used to open on every task that had slipped by, which is the
/// moment people close an app for good. Older tasks can move to Someday in one
/// tap, with Undo, and the next days start smaller (`EasingBack`).
enum WelcomeBackPolicy {
    static let awayDays = 7
    /// A deadline this recent is still worth seeing.
    static let recentDeadlineDays = 2

    private static let lastVisitKey = "lifeboard.home.lastVisit.v1"
    private static let welcomeDayKey = "lifeboard.home.welcomeBackDay.v1"

    /// Notes this visit. True on the day someone comes back, until dismissed.
    /// An absence too short for the card still starts `EasingBack`.
    static func recordVisit(now: Date = Date(), defaults: UserDefaults = .standard, calendar: Calendar = .current) -> Bool {
        let today = calendar.startOfDay(for: now)
        let last = defaults.object(forKey: lastVisitKey) as? Date
        var daysAway = last.flatMap {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: today).day
        } ?? 0
        #if DEBUG
        // The same path as a real return, so the forced card is the real card.
        if ProcessInfo.processInfo.arguments.contains("-LIFEBOARD_FORCE_WELCOME_BACK"),
           (defaults.object(forKey: welcomeDayKey) as? Date) != today {
            daysAway = max(daysAway, awayDays)
        }
        #endif
        if daysAway >= awayDays { defaults.set(today, forKey: welcomeDayKey) }
        BriefingReturn.record(daysAway: daysAway, now: now, defaults: defaults, calendar: calendar)
        EasingBack(daysAway: daysAway, returning: now, calendar: calendar)?.begin(defaults: defaults, now: now, calendar: calendar)
        defaults.set(now, forKey: lastVisitKey)
        return (defaults.object(forKey: welcomeDayKey) as? Date) == today
    }

    static func dismiss(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: welcomeDayKey)
    }

    /// Open tasks whose day has gone by. Must-dos, and deadlines that are
    /// still ahead or only just past, stay where they are.
    static func olderTasks(
        in tasks: [PlanningTaskSummary],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [PlanningTaskSummary] {
        let today = calendar.startOfDay(for: now)
        let recent = calendar.date(byAdding: .day, value: -recentDeadlineDays, to: today) ?? today
        return tasks.filter { task in
            guard task.metadata.unscheduledDisposition == .inbox, task.metadata.commitmentLevel != .mustDo else { return false }
            if let due = task.dueDate { return due < recent && isPast(task, today: today, calendar: calendar) }
            return task.metadata.planningDay != nil && isPast(task, today: today, calendar: calendar)
        }
    }

    /// The age of the oldest one, by its planned day or else its deadline.
    static func oldestDays(in tasks: [PlanningTaskSummary], now: Date = Date(), calendar: Calendar = .current) -> Int? {
        let days = tasks.compactMap { $0.metadata.planningDay?.startDate(calendar: calendar) ?? $0.dueDate }
        return days.min().flatMap {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: calendar.startOfDay(for: now)).day
        }
    }

    private static func isPast(_ task: PlanningTaskSummary, today: Date, calendar: Calendar) -> Bool {
        guard let planned = task.metadata.planningDay?.startDate(calendar: calendar) else { return true }
        return planned < today
    }
}

/// Tasks put in Someday do not follow the person onto widgets as late.
enum SetAsideTasks {
    static func removing(from tasks: [TaskDefinition], plans: [PlanningTaskSummary], now: Date) -> [TaskDefinition] {
        removing(from: tasks, setAside: Set(plans.filter { $0.metadata.unscheduledDisposition == .someday }.map(\.id)), now: now)
    }

    /// A deadline still ahead keeps its place.
    static func removing(from tasks: [TaskDefinition], setAside: Set<UUID>, now: Date, calendar: Calendar = .current) -> [TaskDefinition] {
        let today = calendar.startOfDay(for: now)
        return tasks.filter { task in
            guard setAside.contains(task.id), let due = task.dueDate else { return true }
            return due >= today
        }
    }
}
