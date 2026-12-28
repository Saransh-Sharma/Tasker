import Foundation
import LifeBoardDomain

/// Turns a habit's stored days into the one shared `HabitRun`.
enum HabitRunBuilder {
    static func run(
        for habit: HabitDefinitionRecord,
        occurrences: [OccurrenceDefinition],
        policy: HabitResiliencePolicy? = nil,
        referenceDate: Date,
        calendar: Calendar = .current
    ) -> HabitRun {
        let days = days(for: habit, occurrences: occurrences, policy: policy, referenceDate: referenceDate, calendar: calendar)
        guard let goal = HabitPeriodGoal(habit.targetConfig) else {
            return HabitRun.daily(
                days.map { .init(number: HabitRun.dayNumber(for: $0.date, calendar: calendar), day: $0.day) },
                allowsCover: habit.kind != .negative
            )
        }
        return periodicRun(days, goal: goal, policy: policy, referenceDate: referenceDate, calendar: calendar)
    }

    /// One entry per calendar day that has a record, oldest first.
    static func days(
        for habit: HabitDefinitionRecord,
        occurrences: [OccurrenceDefinition],
        policy: HabitResiliencePolicy?,
        referenceDate: Date,
        calendar: Calendar
    ) -> [(date: Date, day: HabitRunDay)] {
        let today = calendar.startOfDay(for: referenceDate)
        let target = habit.targetConfig.flatMap { HabitAmountRule.target(for: $0.effectiveTarget) }
        let minimum = habit.targetConfig?.minimumTarget.flatMap { HabitAmountRule.target(for: $0) }
        let latest = Dictionary(grouping: occurrences) {
            calendar.startOfDay(for: HabitRuntimeSupport.occurrenceDate($0))
        }
        .compactMapValues { entries in
            entries.max { HabitRuntimeSupport.occurrenceDate($0) < HabitRuntimeSupport.occurrenceDate($1) }
        }
        return latest
            .filter { $0.key <= today }
            .sorted { $0.key < $1.key }
            .map { date, occurrence in
                if occurrence.state != .completed, isOff(date, policy: policy, calendar: calendar) {
                    return (date, .off)
                }
                return (date, day(for: occurrence, isToday: date == today, target: target, minimum: minimum))
            }
    }

    private static func day(
        for occurrence: OccurrenceDefinition,
        isToday: Bool,
        target: Double?,
        minimum: Double?
    ) -> HabitRunDay {
        let amount = occurrence.recordedValue ?? 0
        switch occurrence.state {
        case .completed:
            guard let target, occurrence.recordedValue != nil, amount < target else { return .done }
            return .small
        case .skipped:
            return .off
        case .pending, .failed, .missed:
            if let minimum, amount >= minimum { return .small }
            return isToday && occurrence.state == .pending ? .pending : .notDone
        }
    }

    private static func isOff(_ date: Date, policy: HabitResiliencePolicy?, calendar: Calendar) -> Bool {
        policy?.isIntentionalOffDay(PlanningDay(date: date, timeZone: calendar.timeZone, calendar: calendar)) ?? false
    }

    private static func periodicRun(
        _ days: [(date: Date, day: HabitRunDay)],
        goal: HabitPeriodGoal,
        policy: HabitResiliencePolicy?,
        referenceDate: Date,
        calendar: Calendar
    ) -> HabitRun {
        let component = goal.component
        guard let first = days.first?.date,
              let firstPeriod = calendar.dateInterval(of: component, for: first) else { return HabitRun() }
        let shownUp = Set(days.filter { $0.day == .done || $0.day == .small }.map(\.date))
        var periods: [HabitRun.Period] = []
        var start = firstPeriod.start
        while start <= referenceDate, let interval = calendar.dateInterval(of: component, for: start) {
            let length = calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 0
            let dates = (0..<max(0, length)).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
            let daysOff = dates.filter { isOff($0, policy: policy, calendar: calendar) }.count
            // Time off lowers the goal; a whole week away asks for nothing.
            periods.append(.init(
                showUps: dates.filter(shownUp.contains).count,
                goal: min(goal.count, length - daysOff)
            ))
            start = interval.end
        }
        return HabitRun.periodic(periods, firstIsPartial: first > firstPeriod.start)
    }

    /// The same rule over Track's day evidence.
    static func run(
        evidence: [HabitOccurrenceEvidence],
        policy: HabitResiliencePolicy,
        today: PlanningDay,
        calendar: Calendar
    ) -> HabitRun {
        HabitRun.daily(evidence.compactMap { occurrence in
            guard let date = occurrence.day.startDate(calendar: calendar) else { return nil }
            let state: HabitRunDay
            switch occurrence.resolution {
            case .completed, .recovered, .abstained: state = .done
            case .offDay, .paused, .manuallySkipped: state = .off
            case .partial: state = .small
            case .unresolved: state = .pending
            default:
                if policy.isIntentionalOffDay(occurrence.day) { state = .off }
                else { state = occurrence.day == today ? .pending : .notDone }
            }
            return .init(number: HabitRun.dayNumber(for: date, calendar: calendar), day: state)
        })
    }
}
