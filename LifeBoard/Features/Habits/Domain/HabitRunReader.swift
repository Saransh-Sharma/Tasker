import Foundation
import LifeBoardDomain

/// One habit's streak with everything a line about it needs: the shared
/// result, the day it was read on, and the calendar its days count in.
struct HabitStreakReading: Equatable, Sendable {
    let habitID: UUID
    let title: String
    let isQuit: Bool
    /// Week or month for a goal of so many days in it; nil for daily habits.
    let goalPeriod: HabitQuotaPeriod?
    let run: HabitRun
    let startOfToday: Date
    let calendar: Calendar

    init(
        habitID: UUID, title: String, isQuit: Bool = false, goalPeriod: HabitQuotaPeriod? = nil,
        run: HabitRun, now: Date, calendar: Calendar
    ) {
        self.habitID = habitID
        self.title = title
        self.isQuit = isQuit
        self.goalPeriod = goalPeriod
        self.run = run
        self.startOfToday = calendar.startOfDay(for: now)
        self.calendar = calendar
    }

    /// Today, as `HabitRun` numbers days.
    var today: Int { HabitRun.dayNumber(for: startOfToday, calendar: calendar) }

    var reconnectOffer: HabitReconnectOffer? { run.reconnectOffer(on: today) }

    func date(of number: Int) -> Date {
        calendar.date(byAdding: .day, value: number - today, to: startOfToday) ?? startOfToday
    }
}

/// Reads streaks with their dated events. It counts the same history the same
/// way as `RecomputeHabitStreaksUseCase` and stores nothing.
struct HabitRunReader: Sendable {
    let habitRepository: HabitRepositoryProtocol
    let occurrenceRepository: OccurrenceRepositoryProtocol
    var policies: RecomputeHabitStreaksUseCase.PolicyReader?
    var weekStartsOn: @Sendable () -> Weekday = { WorkspacePreferencesStore.shared.load().weekStartsOn }

    /// One read for many rows. A habit that no longer exists is left out.
    func readings(for habitIDs: [UUID], now: Date = Date()) async throws -> [UUID: HabitStreakReading] {
        let wanted = Set(habitIDs)
        let all = try await value { habitRepository.fetchAll(completion: $0) }
        let habits = all.filter { wanted.contains($0.id) }
        let calendar = Calendar.habitWeek(weekStartsOn: weekStartsOn())
        let today = calendar.startOfDay(for: now)
        guard let earliest = habits.map({ HabitRunBuilder.readStart(createdAt: $0.createdAt, calendar: calendar) }).min() else { return [:] }
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let stored = try await value { occurrenceRepository.fetchInRange(start: earliest, end: end, completion: $0) }
        let history = Dictionary(grouping: stored.filter { $0.sourceType == .habit }, by: \.sourceID)
        let daysOff = try await policies?() ?? []
        let policyByHabit = Dictionary(daysOff.map { ($0.habitID, $0) }) { old, new in
            old.updatedAt > new.updatedAt ? old : new
        }
        return Dictionary(uniqueKeysWithValues: habits.map { habit in
            let run = HabitRunBuilder.run(
                for: habit, occurrences: history[habit.id] ?? [], policy: policyByHabit[habit.id],
                referenceDate: now, calendar: calendar
            )
            return (habit.id, HabitStreakReading(
                habitID: habit.id, title: habit.title, isQuit: habit.kind == .negative,
                goalPeriod: HabitPeriodGoal(habit.targetConfig)?.period, run: run, now: now, calendar: calendar
            ))
        })
    }

    func reading(for habitID: UUID, now: Date = Date()) async throws -> HabitStreakReading? {
        try await readings(for: [habitID], now: now)[habitID]
    }

    private func value<T: Sendable>(
        _ start: (@escaping @Sendable (Result<T, Error>) -> Void) -> Void
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            start { continuation.resume(with: $0) }
        }
    }
}

extension RecomputeHabitStreaksUseCase {
    /// A reader over the same repositories the recount uses, for the streak
    /// sheet and row facts.
    var runReader: HabitRunReader {
        HabitRunReader(habitRepository: habitRepository, occurrenceRepository: occurrenceRepository, policies: policies)
    }
}
