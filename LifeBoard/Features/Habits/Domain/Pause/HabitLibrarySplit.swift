import Foundation
import LifeBoardDomain

/// A paused habit and when it is back.
struct PausedHabit: Equatable, Identifiable, Sendable {
    let row: HabitLibraryRow
    let state: HabitPauseState

    var id: UUID { row.habitID }
}

/// The library by what each habit asks for. A pause with an end is kept with
/// the days off, not on the habit, so a row alone cannot say it is paused.
struct HabitLibrarySplit: Equatable, Sendable {
    let active: [HabitLibraryRow]
    let paused: [PausedHabit]
    let archived: [HabitLibraryRow]

    init(rows: [HabitLibraryRow], policies: [HabitResiliencePolicy], now: Date = Date(), calendar: Calendar = .current) {
        // Two devices can each have made one; the newest counts.
        let policyByHabit = Dictionary(policies.map { ($0.habitID, $0) }) { old, new in
            old.updatedAt > new.updatedAt ? old : new
        }
        var active: [HabitLibraryRow] = []
        var paused: [PausedHabit] = []
        for row in rows where row.isArchived == false {
            let state = HabitPauseState(isPaused: row.isPaused, policy: policyByHabit[row.habitID], now: now, calendar: calendar)
            if state == .active { active.append(row) } else { paused.append(PausedHabit(row: row, state: state)) }
        }
        self.active = active
        self.paused = paused
        archived = rows.filter(\.isArchived)
    }
}
