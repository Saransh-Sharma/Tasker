import Foundation
import LifeBoardDomain

/// The order Start the day lists today's tasks in: picked last night, already
/// must-do, timed today, due today, then the shortest, then by title.
enum DayOpenOrder {
    private struct Key {
        let rank: Int
        let duration: TimeInterval
        let title: String
        let id: String
    }

    static func ranked(
        _ tasks: [PlanningTaskSummary],
        anchorTaskID: UUID?,
        day: Date,
        calendar: Calendar = .current
    ) -> [PlanningTaskSummary] {
        let keyed = tasks.map { task in
            (task: task, key: Key(
                rank: rank(task, anchorTaskID: anchorTaskID, day: day, calendar: calendar),
                duration: task.estimatedDuration ?? .infinity,
                title: task.title,
                id: task.id.uuidString
            ))
        }
        return keyed.sorted { precedes($0.key, $1.key) }.map(\.task)
    }

    /// Waiting, paused and Someday tasks stay on the list, after everything
    /// that can be done today.
    private static func rank(_ task: PlanningTaskSummary, anchorTaskID: UUID?, day: Date, calendar: Calendar) -> Int {
        if FromEarlier.isSetAside(task.metadata) { return 5 }
        if task.id == anchorTaskID { return 0 }
        if task.metadata.commitmentLevel == .mustDo { return 1 }
        if isTimed(task, on: day, calendar: calendar) { return 2 }
        if isDue(task, on: day, calendar: calendar) { return 3 }
        return 4
    }

    private static func precedes(_ lhs: Key, _ rhs: Key) -> Bool {
        if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
        if lhs.duration != rhs.duration { return lhs.duration < rhs.duration }
        let titles = lhs.title.localizedStandardCompare(rhs.title)
        if titles != .orderedSame { return titles == .orderedAscending }
        return lhs.id < rhs.id
    }

    /// A start at midnight is how a task with only a day is stored; it is not a time.
    private static func isTimed(_ task: PlanningTaskSummary, on day: Date, calendar: Calendar) -> Bool {
        guard let start = task.scheduledStartAt, calendar.isDate(start, inSameDayAs: day) else { return false }
        return TaskScheduleNormalizer.isDateOnly(start, calendar: calendar) == false
    }

    static func isDue(_ task: PlanningTaskSummary, on day: Date, calendar: Calendar) -> Bool {
        guard let due = task.dueDate else { return false }
        return calendar.startOfDay(for: due) <= calendar.startOfDay(for: day)
    }
}
