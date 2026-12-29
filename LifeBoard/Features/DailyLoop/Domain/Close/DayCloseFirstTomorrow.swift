import Foundation

/// Tomorrow's first task and the time picked for it.
///
/// A task has no field for a suggested time, so a picked time is a time block.
/// Nothing is written for a time the person did not pick.
enum DayCloseFirstTomorrow {
    /// Free starts to offer, on the hour, earliest first.
    static func startTimes(
        on tomorrow: Date,
        duration: TimeInterval,
        busy: [DateInterval],
        hours: ClosedRange<Int> = 7...18,
        limit: Int = 6,
        calendar: Calendar = .current
    ) -> [Date] {
        let starts = hours.compactMap { calendar.date(bySettingHour: $0, minute: 0, second: 0, of: tomorrow) }
        let free = starts.filter { start in
            let end = start.addingTimeInterval(duration)
            return busy.contains { $0.start < end && $0.end > start } == false
        }
        return Array(free.prefix(limit))
    }

    static func duration(of task: PlanningTaskSummary) -> TimeInterval {
        guard let estimate = task.estimatedDuration, estimate > 0 else { return 30 * 60 }
        return estimate
    }

    /// The same change with the task's block at `start`. A block already
    /// following the task to tomorrow is moved there rather than joined by a
    /// second one.
    static func placing(
        _ task: PlanningTaskSummary,
        at start: Date,
        in mutations: [PlanMutation],
        now: Date
    ) -> [PlanMutation] {
        var result = mutations
        for index in result.indices {
            guard case .saveTimeBlock(let before, var block) = result[index], block.taskID == task.id else { continue }
            let length = block.duration
            block.startAt = start
            block.endAt = start.addingTimeInterval(length)
            result[index] = .saveTimeBlock(before: before, after: block)
            return result
        }
        result.append(.saveTimeBlock(before: nil, after: InternalTimeBlock(
            title: task.title,
            startAt: start,
            endAt: start.addingTimeInterval(duration(of: task)),
            taskID: task.id,
            planningContext: task.metadata.planningContext,
            createdAt: now,
            updatedAt: now
        )))
        return result
    }
}
