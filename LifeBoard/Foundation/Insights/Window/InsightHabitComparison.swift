import Foundation
import LifeBoardDomain

/// The days a habit can be judged by: since it was made, without days off.
struct InsightHabitSpan: Equatable, Sendable {
    /// `nil` when unknown; the first log stands in for it.
    var createdAt: Date?
    /// Its days off, and its pauses that have an end.
    var policy: HabitResiliencePolicy?

    static func all(habits: [HabitLibraryRow], policies: [HabitResiliencePolicy]) -> [UUID: InsightHabitSpan] {
        // Two devices can each have stored a policy; the newest is the one in use.
        let newest = Dictionary(policies.map { ($0.habitID, $0) }) { $0.updatedAt > $1.updatedAt ? $0 : $1 }
        return Dictionary(
            habits.map { ($0.habitID, InsightHabitSpan(createdAt: $0.createdAt, policy: newest[$0.habitID])) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    func contains(_ day: Date, firstLog: Date, calendar: Calendar) -> Bool {
        guard day >= calendar.startOfDay(for: createdAt ?? firstLog) else { return false }
        return policy?.isDayOff(PlanningDay(date: day, timeZone: calendar.timeZone, calendar: calendar)) != true
    }
}

/// Focus on the days a habit was done, beside focus on the other days.
///
/// Two counts and nothing else: which one led to the other is not known.
struct InsightHabitComparison: Equatable, Identifiable, Sendable {
    typealias Mark = InsightWindow.WhyRow.Mark

    static let minimumDaysPerSide = 5
    static let minimumDays = 14
    /// Days read back from yesterday; today is not over. Habit logs are loaded
    /// for `InsightsRecordHistory.daysRead` days with today, and a day before
    /// those would look like one without the habit.
    static let daysRead = InsightsRecordHistory.daysRead - 1
    /// Two shares closer than this are not worth a card.
    static let minimumDifference = 0.2
    /// What `EvaInsightStateStore` files a hidden comparison under.
    static let hiddenKind = "insights_habit_comparison"

    let habitID: UUID
    let habitTitle: String
    /// The days on each side, oldest first; counted when they had focus.
    let habitMarks: [Mark]
    let otherMarks: [Mark]

    /// The habit alone, so a hidden comparison stays hidden as days pass.
    var id: String { "insights.habitComparison.\(habitID.uuidString)" }

    var habitDays: Int { habitMarks.count }
    var focusOnHabitDays: Int { habitMarks.filter(\.isCounted).count }
    var otherDays: Int { otherMarks.count }
    var focusOnOtherDays: Int { otherMarks.filter(\.isCounted).count }

    var title: String { String(localized: "On days with \(habitTitle)") }

    var detail: String {
        String(localized: "Focus on \(focusOnHabitDays) of \(habitDays) days · other days \(focusOnOtherDays) of \(otherDays)")
    }

    var whyRows: [InsightWindow.WhyRow] {
        [
            .init(title: String(localized: "With \(habitTitle)"), marks: habitMarks),
            .init(title: String(localized: "Other days"), marks: otherMarks)
        ]
    }

    private var difference: Double {
        abs(Double(focusOnHabitDays) / Double(habitDays) - Double(focusOnOtherDays) / Double(otherDays))
    }

    /// The first comparison the person has not hidden.
    static func firstShown(of comparisons: [InsightHabitComparison], hidden: Set<String>) -> InsightHabitComparison? {
        comparisons.first { hidden.contains($0.id) == false }
    }

    /// The habit with the widest gap, or `nil` when none has enough days.
    static func best(
        events: [NormalizedLifeEvent],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> InsightHabitComparison? {
        ranked(events: events, now: now, calendar: calendar).first
    }

    /// Every habit with enough days on both sides, the widest gap first.
    static func ranked(
        events: [NormalizedLifeEvent],
        spans: [UUID: InsightHabitSpan] = [:],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [InsightHabitComparison] {
        let today = calendar.startOfDay(for: now)
        let days = (1...daysRead).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let focusDays = Set(events.filter { $0.domain == "focus" }.map { calendar.startOfDay(for: $0.occurredAt) })
        guard focusDays.isEmpty == false else { return [] }

        let habits = Dictionary(grouping: events.filter { $0.domain == "habit" }, by: \.sourceID)
        return habits.compactMap { habitID, logs -> InsightHabitComparison? in
            guard let title = logs.first?.evidence.first?.display else { return nil }
            let done = Set(logs.map { calendar.startOfDay(for: $0.occurredAt) })
            guard let first = done.min() else { return nil }
            // A day in the span without a log is an other day, never an absent one.
            let span = spans[habitID] ?? InsightHabitSpan()
            let lived = days.filter { span.contains($0, firstLog: first, calendar: calendar) }
            func marks(_ side: [Date]) -> [Mark] {
                side.map { Mark(day: $0, isCounted: focusDays.contains($0)) }
            }
            let result = InsightHabitComparison(
                habitID: habitID,
                habitTitle: title,
                habitMarks: marks(lived.filter { done.contains($0) }),
                otherMarks: marks(lived.filter { done.contains($0) == false })
            )
            guard lived.count >= minimumDays,
                  result.habitDays >= minimumDaysPerSide,
                  result.otherDays >= minimumDaysPerSide,
                  result.difference >= minimumDifference else { return nil }
            return result
        }
        .sorted { lhs, rhs in
            if lhs.difference != rhs.difference { return lhs.difference > rhs.difference }
            return lhs.habitTitle != rhs.habitTitle ? lhs.habitTitle < rhs.habitTitle : lhs.id < rhs.id
        }
    }
}
