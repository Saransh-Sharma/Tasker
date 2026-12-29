import Foundation

/// How many of a day's habits were kept.
struct DayHabitTally: Equatable, Sendable {
    var kept: Int
    var due: Int
}

/// "5 done · 4 left · 2 moved · 1h 40m focus · 2 of 3 habits".
///
/// A fact that is unknown, or zero, is left out: a row of zeros says nothing
/// about a day. `nil` when nothing is left to say.
enum DayCloseHeader {
    static func text(
        done: Int?,
        left: Int,
        moved: Int = 0,
        focusMinutes: Int?,
        habits: DayHabitTally?
    ) -> String? {
        var facts: [String] = []
        if let done, done > 0 { facts.append(String(localized: "\(done) done")) }
        if left > 0 { facts.append(String(localized: "\(left) left")) }
        if moved > 0 { facts.append(String(localized: "\(moved) moved")) }
        if let focusMinutes, focusMinutes > 0 {
            facts.append(String(localized: "\(compact(minutes: focusMinutes)) focus"))
        }
        if let habits, habits.due > 0 {
            facts.append(habits.due == 1
                ? String(localized: "\(habits.kept) of 1 habit")
                : String(localized: "\(habits.kept) of \(habits.due) habits"))
        }
        return facts.isEmpty ? nil : facts.joined(separator: RowFact.separator)
    }

    /// "1h 40m", as Home's header writes it.
    private static func compact(minutes: Int) -> String {
        if minutes < 60 { return String(localized: "\(minutes)m") }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? String(localized: "\(hours)h") : String(localized: "\(hours)h \(rest)m")
    }
}
