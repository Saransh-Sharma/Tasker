import Foundation

/// What the Habits section on Track shows.
enum TrackHabitsTodayState: Equatable {
    case loading
    case failed
    /// No active habit at all: one card with one action.
    case none
    case list

    static func resolve(rowCount: Int, habitCount: Int, hasLoaded: Bool, isLoading: Bool, hasError: Bool) -> Self {
        if rowCount > 0 { return .list }
        if hasLoaded == false || isLoading { return .loading }
        if hasError { return .failed }
        return habitCount == 0 ? .none : .list
    }
}

/// "2 of 5" in the section's title.
struct TrackHabitsTodayProgress: Equatable {
    let done: Int
    let due: Int

    struct Habit: Equatable {
        let isDone: Bool
        /// A skipped habit, or one that records only slips, asks for nothing
        /// today, so it is in neither number.
        let asksToday: Bool
    }

    init(_ habits: [Habit]) {
        let asking = habits.filter(\.asksToday)
        done = asking.filter(\.isDone).count
        due = asking.count
    }

    var title: String {
        due == 0 ? String(localized: "Habits") : String(localized: "Habits · \(done) of \(due)")
    }
}
