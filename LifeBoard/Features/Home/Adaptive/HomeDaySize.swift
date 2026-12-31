import Foundation
import LifeBoardDomain

/// Whether the work left today fits in the time left today.
///
/// `CapacityBudget` covers the whole working day, so at 4 PM it still counts
/// the morning as available. This counts from now.
enum HomeDaySize {
    /// Less than this is noise in anyone's estimates.
    static let overrunThreshold: TimeInterval = 30 * 60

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
        HomeDayFacts(
            day: calendar.startOfDay(for: now),
            openTaskCount: openTasks.count,
            plannedDuration: SlippingDay.work(in: openTasks),
            workingIntervals: plan?.workingIntervals,
            busy: SlippingDay.busy(blocks: plan?.blocks ?? [], events: plan?.commitments ?? [], tasks: openTasks)
        )
    }

    /// Today's open tasks, by the rule Start the day and Close the day use. The
    /// plan adds none of its own.
    static func openTasks(
        in planningTasks: [PlanningTaskSummary],
        plan: PlanDaySnapshot?,
        now: Date,
        calendar: Calendar = .current
    ) -> [PlanningTaskSummary] {
        TodaysOpenTasks.all(in: planningTasks, on: now, calendar: calendar)
    }
}

extension HomeLifeOSProjectionStore {
    var openTasksToday: [PlanningTaskSummary] { openTasks(on: presentationDate) }

    func openTasks(on day: Date) -> [PlanningTaskSummary] {
        // The agenda is the observed value; `planningTasks` is not.
        _ = taskAgenda
        return TodaysOpenTasks.all(in: planningTasks, on: day)
    }

    /// Today's size for the Capacity tile, the figure Plan shows.
    var daySize: CapacityBudget? {
        _ = taskAgenda
        return planSnapshot.map { SlippingDay.budget(for: $0, openTasks: planningTasks, now: presentationDate) }
    }

    /// `nil` before the first read, so the header never says a number it lacks.
    var dayFacts: HomeDayFacts? {
        guard hasLoadedCore else { return nil }
        return .make(openTasks: openTasksToday, plan: planSnapshot, now: presentationDate)
    }
}
