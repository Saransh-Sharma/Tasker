import Foundation

/// Days done over days that were due, for the board's score header.
struct HabitBoardWeekScore: Equatable, Sendable {
    static let nothingDue = HabitBoardWeekScore(done: 0, due: 0)

    let done: Int
    let due: Int
    /// The week scored: "This week", or its dates once the board is paged back.
    var title = String(localized: "This week")

    var fraction: Double { due > 0 ? min(1, Double(done) / Double(due)) : 0 }

    /// Nil when nothing was due: there is no share of nothing.
    var percent: Int? { due > 0 ? Int((fraction * 100).rounded()) : nil }

    /// "3 of 9 due days".
    var text: String {
        due > 0 ? String(localized: "\(done) of \(due) due days") : String(localized: "Nothing due")
    }

    var accessibilityText: String {
        guard let percent else { return String(localized: "\(title). Nothing due.") }
        return String(localized: "\(title), \(done) of \(due) due days, \(percent) percent.")
    }
}

extension HabitBoardPresentationBuilder {
    /// Scores the last `dayCount` visible days, leaving out any after `today`
    /// and any before the habit existed.
    ///
    /// - A weekly goal asks for its count, not for seven days, and never for
    ///   more days than the habit has had.
    /// - A monthly goal has no weekly share, so it is left out.
    /// - Every other habit, quit habits included, is due on each scheduled day.
    ///   A covered day was due and not done.
    static func weekScore(
        rows: [HabitBoardRowPresentation],
        goals: [UUID: HabitPeriodGoal],
        today: Date,
        dayCount: Int = 7,
        calendar: Calendar = .current
    ) -> HabitBoardWeekScore {
        let lastDay = calendar.startOfDay(for: today)
        var done = 0
        var due = 0

        for row in rows {
            let cells = row.cells.suffix(dayCount).filter { $0.date <= lastDay && $0.state != .future }
            let doneDays = cells.filter { isDone($0.state) }.count

            if let goal = goals[row.habitID] {
                guard goal.period == .week, cells.isEmpty == false else { continue }
                done += min(doneDays, goal.count)
                due += min(goal.count, cells.count)
            } else {
                done += doneDays
                due += cells.filter { isDue($0.state) }.count
            }
        }

        return HabitBoardWeekScore(done: done, due: due)
    }

    private static func isDone(_ state: HabitBoardCellState) -> Bool {
        if case .done = state { return true }
        return false
    }

    private static func isDue(_ state: HabitBoardCellState) -> Bool {
        switch state {
        case .done, .missed, .todayPending, .bridge(_, .covered): true
        case .bridge(_, .skipped), .bridge(_, .notScheduled), .future: false
        }
    }
}
