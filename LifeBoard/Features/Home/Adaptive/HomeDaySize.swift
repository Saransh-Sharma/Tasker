import Foundation
import LifeBoardDomain

/// Whether the work left today fits in the time left today.
///
/// `CapacityBudget` covers the whole working day, so at 4 PM it still counts
/// the morning as available. This counts from now.
enum HomeDaySize {
    /// Less than this is noise in anyone's estimates.
    static let overrunThreshold: TimeInterval = 30 * 60

    /// When the work would be done, or `nil` while it fits. Work is laid around
    /// the commitments still ahead, and rounded up to five minutes so the time
    /// does not move every minute.
    static func finish(
        work: TimeInterval,
        workingIntervals: [DateInterval],
        busy: [DateInterval],
        now: Date,
        calendar: Calendar = .current
    ) -> Date? {
        let ahead = merged(busy, after: now)
        let left = timeLeft(workingIntervals: workingIntervals, busy: ahead, now: now, calendar: calendar)
        guard work > 0, work - left >= overrunThreshold else { return nil }
        var cursor = now
        var remaining = work
        for interval in ahead {
            let free = max(0, interval.start.timeIntervalSince(cursor))
            if free >= remaining { break }
            remaining -= free
            cursor = interval.end
        }
        let step: TimeInterval = 5 * 60
        let finish = cursor.addingTimeInterval(remaining).timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (finish / step).rounded(.up) * step)
    }

    /// Working time from now on, without what is already booked. With no hours
    /// set for today, the day runs to midnight.
    static func timeLeft(
        workingIntervals: [DateInterval],
        busy: [DateInterval],
        now: Date,
        calendar: Calendar = .current
    ) -> TimeInterval {
        let hours: [DateInterval]
        if workingIntervals.isEmpty {
            guard let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return 0 }
            hours = [DateInterval(start: now, end: midnight)]
        } else {
            hours = merged(workingIntervals, after: now)
        }
        let booked = merged(busy, after: now)
        return hours.reduce(0) { total, interval in
            let taken = booked.reduce(0) { $0 + (interval.intersection(with: $1)?.duration ?? 0) }
            return total + interval.duration - taken
        }
    }

    /// The parts after `now`, in order, with overlaps joined.
    private static func merged(_ intervals: [DateInterval], after now: Date) -> [DateInterval] {
        var result: [DateInterval] = []
        let ahead = intervals.filter { $0.end > now }
            .map { DateInterval(start: max($0.start, now), end: $0.end) }
            .sorted { $0.start < $1.start }
        for interval in ahead {
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                result.append(interval)
            }
        }
        return result
    }
}

/// What Home's header needs to know about today, free of any store.
struct HomeDayFacts: Equatable {
    var day: Date
    var openTaskCount: Int
    var plannedDuration: TimeInterval
    /// `nil` until the plan is read: the finish time is then unknown.
    var workingIntervals: [DateInterval]?
    var busy: [DateInterval] = []

    static func make(
        openTasks: [PlanningTaskSummary],
        plan: PlanDaySnapshot?,
        now: Date,
        calendar: Calendar = .current
    ) -> HomeDayFacts {
        // A fixed block that holds one of these tasks is the work itself.
        let taskIDs = Set(openTasks.map(\.id))
        let ownBlocks = Set((plan?.blocks ?? []).filter { $0.taskID.map(taskIDs.contains) == true }.map(\.id.uuidString))
        let busy = (plan?.commitments ?? []).filter {
            ownBlocks.contains($0.id) == false && $0.duration <= HomeHeroCommitmentPolicy.longestCommitment
        }
        return HomeDayFacts(
            day: calendar.startOfDay(for: now),
            openTaskCount: openTasks.count,
            plannedDuration: openTasks.reduce(0) { $0 + max(0, $1.estimatedDuration ?? 0) },
            workingIntervals: plan?.workingIntervals,
            busy: busy.map { DateInterval(start: $0.startAt, end: $0.endAt) }
        )
    }

    /// Today's open tasks: Home's own list plus tasks that only carry a time.
    /// Work from earlier days has its own row and is not counted.
    static func openTasks(
        in planningTasks: [PlanningTaskSummary],
        plan: PlanDaySnapshot?,
        now: Date,
        calendar: Calendar = .current
    ) -> [PlanningTaskSummary] {
        let agenda = HomeTaskAgendaProjection.build(tasks: planningTasks, selectedDate: now, now: now, calendar: calendar)
        let listed = Set(agenda.tasks.map(\.id))
        let planned = Set((plan?.plannedTasks ?? []).map(\.id))
        return agenda.dueTasks + planningTasks.filter { planned.contains($0.id) && listed.contains($0.id) == false }
    }
}

extension HomeLifeOSProjectionStore {
    var openTasksToday: [PlanningTaskSummary] {
        // The agenda is the observed value; `planningTasks` is not.
        _ = taskAgenda
        return HomeDayFacts.openTasks(in: planningTasks, plan: planSnapshot, now: presentationDate)
    }

    /// `nil` before the first read, so the header never says a number it lacks.
    var dayFacts: HomeDayFacts? {
        guard hasLoadedCore else { return nil }
        return .make(openTasks: openTasksToday, plan: planSnapshot, now: presentationDate)
    }
}
