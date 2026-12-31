import Foundation
@testable import LifeBoard

/// Reads the stores a `HabitLoggingFixture` writes, so a test sees what was
/// saved and not what was assumed.
final class HabitLoggingReadRepository: HabitRuntimeReadRepositoryProtocol {
    private let habits: HabitMemoryStore
    private let occurrences: OccurrenceMemoryStore

    init(_ fixture: HabitLoggingFixture) {
        habits = fixture.habits
        occurrences = fixture.occurrences
    }

    func fetchAgendaHabits(for date: Date, completion: @escaping @Sendable (Result<[HabitOccurrenceSummary], Error>) -> Void) {
        completion(.success([]))
    }

    func fetchHistory(
        habitIDs: [UUID],
        endingOn date: Date,
        dayCount: Int,
        completion: @escaping @Sendable (Result<[HabitHistoryWindow], Error>) -> Void
    ) {
        completion(.success(habitIDs.map { habitID in
            HabitHistoryWindow(habitID: habitID, marks: HabitRuntimeSupport.dayMarks(
                from: occurrences.all.filter { $0.sourceID == habitID }, endingOn: date, dayCount: dayCount
            ))
        }))
    }

    func fetchSignals(start: Date, end: Date, completion: @escaping @Sendable (Result<[HabitOccurrenceSummary], Error>) -> Void) {
        completion(.success([]))
    }

    func fetchHabitLibrary(includeArchived: Bool, completion: @escaping @Sendable (Result<[HabitLibraryRow], Error>) -> Void) {
        completion(.success(habits.all.map(Self.row(for:))))
    }

    static func row(for habit: HabitDefinitionRecord) -> HabitLibraryRow {
        HabitLibraryRow(
            habitID: habit.id, title: habit.title, kind: habit.kind, trackingMode: habit.trackingMode,
            lifeAreaID: habit.lifeAreaID, lifeAreaName: "Mind", isPaused: false, isArchived: false,
            currentStreak: habit.streakCurrent, bestStreak: habit.streakBest,
            targetConfig: habit.targetConfig, createdAt: habit.createdAt
        )
    }
}

extension HabitLoggingFixture {
    var logger: HabitTodayLogger {
        let repository = HabitLoggingReadRepository(self)
        return HabitTodayLogger(
            library: GetHabitLibraryUseCase(readRepository: repository),
            history: GetHabitHistoryUseCase(readRepository: repository),
            resolve: resolve, reset: reset, amounts: logAmount
        )
    }
}
