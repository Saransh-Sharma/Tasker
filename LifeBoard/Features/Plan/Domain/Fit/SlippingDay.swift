import Foundation
import Observation

/// Whether the estimated work left today still fits before the working day
/// ends. It needs no time blocks: a list of tasks with estimates is enough.
///
/// Home's row, Plan's header and week, and Make it fit all measure a day here,
/// so "1h 20m over" is the same number on each.
enum SlippingDay {
    enum Verdict: Equatable, Sendable {
        case fits
        case over(by: TimeInterval, finishTime: Date)
    }

    /// The exact fit, however small the difference.
    struct Measure: Equatable, Sendable {
        let work: TimeInterval
        let timeLeft: TimeInterval
        /// Rounded up to five minutes, so it does not change every minute.
        let finishTime: Date

        var missingEstimateCount = 0
        var hasWorkingHours = true
        var over: TimeInterval { max(0, work - timeLeft) }
        /// A lower bound cannot confirm the work fits.
        var fits: Bool { hasWorkingHours && missingEstimateCount == 0 && over < 60 }
    }

    /// Less than 30 minutes over is noise in anyone's estimates.
    static func evaluate(
        tasks: [PlanningTaskSummary],
        blocks: [InternalTimeBlock],
        events: [PlanningFixedCommitment],
        workingHours: [DateInterval],
        now: Date,
        calendar: Calendar = .current
    ) -> Verdict {
        let measure = measure(
            work: work(in: tasks),
            busy: busy(blocks: blocks, events: events, tasks: tasks),
            workingHours: workingHours, now: now, calendar: calendar
        )
        guard measure.over >= HomeDaySize.overrunThreshold else { return .fits }
        return .over(by: measure.over, finishTime: measure.finishTime)
    }

    /// Only estimates count; a task without one adds nothing.
    static func work(in tasks: [PlanningTaskSummary]) -> TimeInterval {
        tasks.reduce(0) { $0 + max(0, $1.estimatedDuration ?? 0) }
    }

    /// Time taken by something other than `tasks`: events and fixed blocks. A
    /// block made for one of the tasks is that work, not time away from it.
    static func busy(
        blocks: [InternalTimeBlock],
        events: [PlanningFixedCommitment],
        tasks: [PlanningTaskSummary]
    ) -> [DateInterval] {
        let taskIDs = Set(tasks.map(\.id))
        let own = blocks.filter { $0.taskID.map(taskIDs.contains) == true }
        let ownIDs = Set(own.map(\.id.uuidString))
        let fixed = blocks.filter { $0.isFixed && ownIDs.contains($0.id.uuidString) == false }
            .map { DateInterval(start: $0.startAt, end: $0.endAt) }
        let booked = events.filter { ownIDs.contains($0.id) == false }
            .map { DateInterval(start: $0.startAt, end: $0.endAt) }
        // An all-day conference is a setting, not an appointment.
        return (fixed + booked).filter { $0.duration <= HomeHeroCommitmentPolicy.longestCommitment }
    }

    static func measure(
        work: TimeInterval,
        busy: [DateInterval],
        workingHours: [DateInterval],
        now: Date,
        calendar: Calendar = .current
    ) -> Measure {
        Measure(
            work: work,
            timeLeft: HomeDaySize.timeLeft(workingIntervals: workingHours, busy: busy, now: now, calendar: calendar),
            finishTime: finish(work: work, busy: busy, now: now)
        )
    }

    /// The work laid from now on around what is booked.
    private static func finish(work: TimeInterval, busy: [DateInterval], now: Date) -> Date {
        guard work > 0 else { return now }
        var cursor = now
        var remaining = work
        for interval in busy.sorted(by: { $0.start < $1.start }) where interval.end > cursor {
            let free = max(0, interval.start.timeIntervalSince(cursor))
            if free >= remaining { break }
            remaining -= free
            cursor = interval.end
        }
        let step: TimeInterval = 5 * 60
        let finish = cursor.addingTimeInterval(remaining).timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (finish / step).rounded(.up) * step)
    }
}

extension SlippingDay {
    /// How far over today is, or `nil` when it is not worth saying. Home's row
    /// and Plan's header both ask this, and nothing else decides for them.
    static func overrun(in facts: HomeDayFacts?, now: Date, calendar: Calendar = .current) -> TimeInterval? {
        guard let facts, let hours = facts.workingIntervals, calendar.isDate(facts.day, inSameDayAs: now) else { return nil }
        let measure = measure(
            work: facts.plannedDuration, busy: facts.busy, workingHours: hours, now: now, calendar: calendar
        )
        return measure.over >= HomeDaySize.overrunThreshold ? measure.over : nil
    }
}

extension SlippingDay {
    /// Any day's work against its time, in the shape Plan's labels read. Today
    /// counts from now; another day counts whole.
    ///
    /// The day's own `capacity` counts only tasks planned for it, so a task due
    /// that day was missing: the week said less was over than the day did.
    static func budget(
        for day: PlanDaySnapshot,
        openTasks: [PlanningTaskSummary],
        now: Date,
        calendar: Calendar = .current
    ) -> CapacityBudget {
        guard let start = day.day.startDate(calendar: calendar) else { return day.capacity }
        let isToday = calendar.isDate(start, inSameDayAs: now)
        let from = isToday ? now : start
        let tasks = TodaysOpenTasks.all(in: openTasks, on: from, calendar: calendar)
        let size = measure(
            work: work(in: tasks),
            busy: busy(blocks: day.blocks, events: day.commitments, tasks: tasks),
            workingHours: day.workingIntervals, now: from, calendar: calendar
        )
        var budget = day.capacity
        budget.plannedEstimatedDuration = size.work
        budget.missingEstimateCount = tasks.filter { $0.estimatedDuration == nil }.count
        if budget.workingDuration > 0 {
            budget.usableDuration = size.timeLeft
        } else if isToday, size.over >= HomeDaySize.overrunThreshold {
            // With no hours set, today runs to midnight and can still be over.
            budget.workingDuration = max(1, size.timeLeft)
            budget.usableDuration = size.timeLeft
        } else {
            budget.usableDuration = 0
        }
        return budget
    }
}

/// How often a slipping day is brought up. Twice a day is help; more is
/// nagging.
///
/// One time lasts from the day running over until it fits again, however often
/// it is drawn and on however many screens. The third time stays quiet.
@MainActor
@Observable
final class SlippingDayLog {
    static let shared = SlippingDayLog()
    static let dailyLimit = 2
    private static let timesKey = "lifeOS.plan.slippingDay.times.v1"
    private static let openKey = "lifeOS.plan.slippingDay.open.v1"

    private var times: [Date]
    /// Set while the day is over and being shown.
    private var openedAt: Date?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let calendar: Calendar

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
        times = (defaults.array(forKey: Self.timesKey) as? [Date]) ?? []
        openedAt = defaults.object(forKey: Self.openKey) as? Date
    }

    /// Whether a day that is over may be shown now. Reading changes nothing.
    func allows(now: Date = Date()) -> Bool {
        isOpen(now) || today(now).count < Self.dailyLimit
    }

    /// Call when a screen learns whether the day is over.
    func note(isOver: Bool, now: Date = Date()) {
        if isOver {
            guard isOpen(now) == false, today(now).count < Self.dailyLimit else { return }
            times = today(now) + [now]
            openedAt = now
        } else {
            guard openedAt != nil else { return }
            openedAt = nil
        }
        defaults.set(times, forKey: Self.timesKey)
        defaults.set(openedAt, forKey: Self.openKey)
    }

    private func isOpen(_ now: Date) -> Bool {
        openedAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false
    }

    private func today(_ now: Date) -> [Date] { times.filter { calendar.isDate($0, inSameDayAs: now) } }
}
