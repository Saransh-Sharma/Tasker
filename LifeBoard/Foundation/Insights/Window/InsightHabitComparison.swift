import Foundation

/// Focus on the days a habit was done, beside focus on the other days.
///
/// Two counts and nothing else: which one led to the other is not known.
struct InsightHabitComparison: Equatable, Sendable {
    static let minimumDaysPerSide = 5
    static let minimumDays = 14
    /// Days read back from yesterday; today is not over.
    static let daysRead = 30
    /// Two shares closer than this are not worth a card.
    static let minimumDifference = 0.2

    let habitTitle: String
    let habitDays: Int
    let focusOnHabitDays: Int
    let otherDays: Int
    let focusOnOtherDays: Int

    var title: String { String(localized: "On days with \(habitTitle)") }

    var detail: String {
        String(localized: "Focus on \(focusOnHabitDays) of \(habitDays) days · other days \(focusOnOtherDays) of \(otherDays)")
    }

    private var difference: Double {
        abs(Double(focusOnHabitDays) / Double(habitDays) - Double(focusOnOtherDays) / Double(otherDays))
    }

    /// The habit with the widest gap, or `nil` when none has enough days.
    static func best(
        events: [NormalizedLifeEvent],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> InsightHabitComparison? {
        let today = calendar.startOfDay(for: now)
        let days = (1...daysRead).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let focusDays = Set(events.filter { $0.domain == "focus" }.map { calendar.startOfDay(for: $0.occurredAt) })
        guard focusDays.isEmpty == false else { return nil }

        let habits = Dictionary(grouping: events.filter { $0.domain == "habit" }, by: \.sourceID)
        return habits.values.compactMap { logs -> InsightHabitComparison? in
            guard let title = logs.first?.evidence.first?.display else { return nil }
            let done = Set(logs.map { calendar.startOfDay(for: $0.occurredAt) })
            guard let first = done.min() else { return nil }
            // Days before the habit's first log say nothing about it.
            let lived = days.filter { $0 >= first }
            let with = lived.filter(done.contains)
            let without = lived.filter { done.contains($0) == false }
            guard lived.count >= minimumDays,
                  with.count >= minimumDaysPerSide,
                  without.count >= minimumDaysPerSide else { return nil }
            let result = InsightHabitComparison(
                habitTitle: title,
                habitDays: with.count,
                focusOnHabitDays: with.filter(focusDays.contains).count,
                otherDays: without.count,
                focusOnOtherDays: without.filter(focusDays.contains).count
            )
            return result.difference >= minimumDifference ? result : nil
        }
        .min { lhs, rhs in
            lhs.difference != rhs.difference
                ? lhs.difference > rhs.difference
                : lhs.habitTitle < rhs.habitTitle
        }
    }
}
