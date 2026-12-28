import Foundation
import LifeBoardDomain

extension HomeViewModel {
    /// The stored streak moved by this one tap. The saved value replaces it as
    /// soon as the shared rule has run.
    func optimisticStreak(for row: HomeHabitRow, dayState: HabitDayState, on date: Date) -> Int {
        let wasDone = row.last14Days.contains {
            Calendar.current.isDate($0.date, inSameDayAs: date) && $0.state == .success
        }
        if row.kind == .negative, dayState == .failure { return 0 }
        switch (wasDone, dayState == .success) {
        case (false, true): return row.currentStreak + 1
        case (true, false): return max(0, row.currentStreak - 1)
        default: return row.currentStreak
        }
    }
}
