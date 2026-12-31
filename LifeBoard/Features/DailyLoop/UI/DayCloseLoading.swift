import LifeBoardDomain
import SwiftUI

/// Loads the day with the shell's move use case in hand, so what Close the day
/// and Start the day decide also settles deadlines and time blocks.
struct DayCloseLoading: ViewModifier {
    let store: DayCloseStore
    @Environment(\.moveTasks) private var moves
    @Environment(\.makeItFit) private var fit

    func body(content: Content) -> some View {
        content.task {
            store.moveTasks = moves?.useCase
            store.evening.thirdMove = fit?.plan
            await store.load()
        }
    }
}

/// Counts a day's kept habits for Close the day's line of facts. The shell
/// injects it; without it the line leaves habits out.
struct DayHabitTallyReader: Sendable {
    let repository: any HabitRuntimeReadRepositoryProtocol

    /// `nil` when the habits could not be read, which is not "0 kept".
    func tally(on day: Date, calendar: Calendar = .current) async -> DayHabitTally? {
        let habits = try? await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[HabitOccurrenceSummary], Error>) in
            repository.fetchAgendaHabits(for: day) { continuation.resume(with: $0) }
        }
        return habits.map { Self.tally($0, on: day, calendar: calendar) }
    }

    /// Only habits to build that were due that day. A skipped day asked for
    /// nothing, and an occurrence left over from an earlier day is not this one's.
    static func tally(
        _ habits: [HabitOccurrenceSummary],
        on day: Date,
        calendar: Calendar = .current
    ) -> DayHabitTally {
        let due = habits.filter { habit in
            habit.kind == .positive && habit.state != .skipped
                && habit.dueAt.map { calendar.isDate($0, inSameDayAs: day) } == true
        }
        return DayHabitTally(kept: due.count { $0.state == .completed }, due: due.count)
    }
}

extension EnvironmentValues {
    @Entry var dayHabitTally: DayHabitTallyReader? = nil
}
