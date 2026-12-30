import Foundation

/// Shared, side-effect-free day derivation used by Plan and Home.
struct PlanDayProjectionInputs: Sendable {
    let tasks: [PlanningTaskSummary]
    let allBlocks: [InternalTimeBlock]
    let workingProfile: WorkingHoursProfile?
    let calendarContext: PlanningCalendarContext
    let calendarState: PlanningCalendarState
    let calendar: Calendar
    let now: Date
    func snapshot(for day: PlanningDay) -> PlanDaySnapshot {
        let bounds = dayBounds(day)
        let externalCommitments = externalCommitments(for: bounds)
        let blocks = allBlocks.filter { $0.startAt < bounds.end && $0.endAt > bounds.start }
        // The day is read before a day-only start is dropped: for some tasks it
        // is the only thing that says which day.
        let planned = tasks.filter {
            $0.metadata.unscheduledDisposition != .deleted
                && effectivePlanningDay(for: $0) == day
                && $0.metadata.availability == .actionable
        }.map { $0.withoutDayOnlyStart(calendar: calendar) }
        let working = workingIntervals(for: day)
        func budget(_ intervals: [DateInterval]) -> CapacityBudget {
            CapacityBudgetService.calculate(
                workingIntervals: intervals,
                fixedCalendarCommitments: externalCommitments.map { DateInterval(start: $0.startAt, end: $0.endAt) },
                internalFixedBlocks: blocks.filter(\.isFixed).map { DateInterval(start: $0.startAt, end: $0.endAt) },
                userBuffer: workingProfile?.bufferDuration ?? 30 * 60,
                plannedEstimates: planned.map(\.estimatedDuration)
            )
        }
        var capacity = budget(working)
        if let start = day.startDate(calendar: calendar), calendar.isDate(start, inSameDayAs: now) {
            // Today only has the hours still ahead. `workingDuration` stays the
            // whole day's, so an evening reads "0 min open", not "No working
            // hours set".
            capacity.usableDuration = budget(Self.remaining(working, now: now)).usableDuration
        }
        let linkedTaskIDs = Set(blocks.compactMap(\.taskID))
        let timedIntervals = planned.compactMap { task -> DateInterval? in
            guard !linkedTaskIDs.contains(task.id), let start = task.scheduledStartAt else { return nil }
            return DateInterval(start: start, end: task.scheduledEndAt ?? start.addingTimeInterval(task.estimatedDuration ?? 30 * 60))
        }
        let occupied = timedIntervals + externalCommitments.map { DateInterval(start: $0.startAt, end: $0.endAt) }
            + blocks.map { DateInterval(start: $0.startAt, end: $0.endAt) }
        let freeWindows = FreeWindowService.calculate(
            workingIntervals: working,
            occupiedIntervals: occupied
        )
        let unscheduled = tasks.filter {
            effectivePlanningDay(for: $0) == nil
                && $0.metadata.availability == .actionable
                && $0.metadata.unscheduledDisposition == .inbox
        }
        return PlanDaySnapshot(
            workingIntervals: working,
            day: day,
            capacity: capacity,
            commitments: externalCommitments.map {
                PlanningFixedCommitment(
                    id: $0.id,
                    title: $0.title,
                    startAt: $0.startAt,
                    endAt: $0.endAt,
                    source: .externalCalendar
                )
            } + blocks.filter(\.isFixed).map {
                PlanningFixedCommitment(id: $0.id.uuidString, title: $0.title, startAt: $0.startAt, endAt: $0.endAt, source: .internalBlock)
            },
            calendarAuthorization: calendarContext.authorization,
            calendarState: calendarState,
            freeWindows: freeWindows,
            fitsNextCandidates: FitsNextService.candidates(
                tasks: unscheduled,
                windows: freeWindows.upcoming(now: now, minimum: 15 * 60),
                now: now
            ),
            blocks: blocks,
            plannedTasks: planned,
            unscheduledTasks: unscheduled,
            generatedAt: now
        )
    }

    /// The part of each interval still ahead, from the next quarter hour: where
    /// the canvas starts counting open time too.
    static func remaining(_ intervals: [DateInterval], now: Date) -> [DateInterval] {
        let start = FreeWindow.quarterHour(atOrAfter: now)
        return intervals.compactMap { interval in
            interval.end > start ? DateInterval(start: max(interval.start, start), end: interval.end) : nil
        }
    }

    private func effectivePlanningDay(for task: PlanningTaskSummary) -> PlanningDay? {
        Self.effectivePlanningDay(for: task, calendar: calendar)
    }

    /// The day a task is planned for: its planning day, or — for a task that was
    /// only ever given a start time — the day of that start. Every Plan surface
    /// (Day, Week, Backlog, capacity) must read this one rule, or a timed task
    /// is "planned" on Day while Week still lists it as unplanned.
    static func effectivePlanningDay(for task: PlanningTaskSummary, calendar: Calendar) -> PlanningDay? {
        task.metadata.planningDay ?? task.scheduledStartAt.map {
            PlanningDay(date: $0, timeZone: calendar.timeZone, calendar: calendar)
        }
    }

    private func workingIntervals(for day: PlanningDay) -> [DateInterval] {
        guard let start = day.startDate(calendar: calendar) else { return [] }
        let weekday = calendar.component(.weekday, from: start)
        return (workingProfile?.intervalsByWeekday[weekday] ?? []).compactMap { interval in
            guard let intervalStart = calendar.date(byAdding: .minute, value: interval.startMinute, to: start),
                  let intervalEnd = calendar.date(byAdding: .minute, value: interval.endMinute, to: start),
                  intervalEnd > intervalStart else { return nil }
            return DateInterval(start: intervalStart, end: intervalEnd)
        }
    }

    private func externalCommitments(for bounds: (start: Date, end: Date)) -> [CalendarCommitment] {
        calendarContext.commitments.filter {
            !$0.isAllDay && $0.startAt < bounds.end && $0.endAt > bounds.start && $0.endAt > $0.startAt
                && $0.availability != "1" && $0.participation != .declined && $0.eventState != .cancelled
        }
    }

    private func dayBounds(_ day: PlanningDay) -> (start: Date, end: Date) {
        let start = day.startDate(calendar: calendar) ?? calendar.startOfDay(for: Date())
        return (start, calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400))
    }

}

extension PlanningTaskSummary {
    /// A task saved with only a due day is stored with a start at that same
    /// midnight. That start is a day, not a time (`RowFact` reads it the same way).
    func hasDayOnlyStart(calendar: Calendar) -> Bool {
        guard let start = scheduledStartAt, start == dueDate else { return false }
        return TaskScheduleNormalizer.isDateOnly(start, calendar: calendar)
    }

    /// For lists that already know the day: only a real clock time is left.
    func withoutDayOnlyStart(calendar: Calendar) -> PlanningTaskSummary {
        guard hasDayOnlyStart(calendar: calendar) else { return self }
        var task = self
        task.scheduledStartAt = nil
        task.scheduledEndAt = nil
        return task
    }
}
