import Foundation
import LifeBoardDomain

public final class RecomputeHabitStreaksUseCase: @unchecked Sendable {
    public typealias PolicyReader = @Sendable () async throws -> [HabitResiliencePolicy]

    let habitRepository: HabitRepositoryProtocol
    let occurrenceRepository: OccurrenceRepositoryProtocol
    let policies: PolicyReader?
    private let weekStartsOn: @Sendable () -> Weekday

    public init(
        habitRepository: HabitRepositoryProtocol,
        occurrenceRepository: OccurrenceRepositoryProtocol,
        policies: PolicyReader? = nil,
        weekStartsOn: @escaping @Sendable () -> Weekday = { WorkspacePreferencesStore.shared.load().weekStartsOn }
    ) {
        self.habitRepository = habitRepository
        self.occurrenceRepository = occurrenceRepository
        self.policies = policies
        self.weekStartsOn = weekStartsOn
    }

    public func execute(
        habitIDs: [UUID]? = nil,
        referenceDate: Date = Date(),
        completion: @escaping @Sendable (Result<[HabitDefinitionRecord], Error>) -> Void
    ) {
        guard let policies else {
            recompute(habitIDs: habitIDs, referenceDate: referenceDate, policies: [:], completion: completion)
            return
        }
        Task {
            do {
                let byHabit = Dictionary(try await policies().map { ($0.habitID, $0) }) { old, new in
                    old.updatedAt > new.updatedAt ? old : new
                }
                self.recompute(habitIDs: habitIDs, referenceDate: referenceDate, policies: byHabit, completion: completion)
            } catch {
                // Without the days off, a holiday would read as a broken run.
                // The stored numbers are still right, so leave them.
                logWarning(
                    event: "habit_streak_policy_read_failed",
                    message: "Kept stored streaks because days off could not be read",
                    fields: ["error": error.localizedDescription]
                )
                completion(.success([]))
            }
        }
    }

    private func recompute(
        habitIDs: [UUID]?,
        referenceDate: Date,
        policies: [UUID: HabitResiliencePolicy],
        completion: @escaping @Sendable (Result<[HabitDefinitionRecord], Error>) -> Void
    ) {
        habitRepository.fetchAll { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let habits):
                let filteredHabits = habits.filter { habit in
                    guard let habitIDs else { return true }
                    return habitIDs.contains(habit.id)
                }
                guard filteredHabits.isEmpty == false else {
                    completion(.success([]))
                    return
                }
                let calendar = Calendar.habitWeek(weekStartsOn: self.weekStartsOn())
                let earliest = filteredHabits
                    .map { HabitRunBuilder.readStart(createdAt: $0.createdAt, calendar: calendar) }
                    .min() ?? calendar.startOfDay(for: referenceDate)
                let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: referenceDate)) ?? referenceDate
                self.occurrenceRepository.fetchInRange(start: earliest, end: end) { occurrencesResult in
                    switch occurrencesResult {
                    case .failure(let error):
                        completion(.failure(error))
                    case .success(let occurrences):
                        let habitOccurrences = Dictionary(grouping: occurrences.filter { $0.sourceType == .habit }) { $0.sourceID }
                        let group = DispatchGroup()
                        let accumulator = HabitRuntimeAccumulator([HabitDefinitionRecord]())

                        for habit in filteredHabits {
                            var updated = habit
                            let history = habitOccurrences[habit.id] ?? []
                            let marks = HabitRuntimeSupport.dayMarks(
                                from: history,
                                endingOn: referenceDate,
                                dayCount: 14,
                                calendar: calendar
                            )
                            let masks = HabitRuntimeSupport.masks(from: marks)
                            let run = HabitRunBuilder.run(
                                for: habit,
                                occurrences: history,
                                policy: policies[habit.id],
                                referenceDate: referenceDate,
                                calendar: calendar
                            )
                            updated.streakCurrent = run.current
                            updated.streakBest = run.best
                            updated.successMask14 = masks.0
                            updated.failureMask14 = masks.1
                            updated.lastHistoryRollDate = calendar.startOfDay(for: referenceDate)

                            // Skip the write when recomputation changed nothing.
                            //
                            // This ran unconditionally, so every habit was saved
                            // on each recompute — and because recompute is
                            // reached from ordinary habit edits, a single update
                            // that only moved a project link produced three
                            // identical repository writes. Each one is a Core
                            // Data save, a CloudKit push and a
                            // `.homeHabitMutation` notification.
                            //
                            // The habit is still returned so callers see the
                            // full set; only the redundant persistence is
                            // avoided, which cannot change behavior because the
                            // written values would have been identical.
                            guard updated.streakCurrent != habit.streakCurrent
                                || updated.streakBest != habit.streakBest
                                || updated.successMask14 != habit.successMask14
                                || updated.failureMask14 != habit.failureMask14
                                || updated.lastHistoryRollDate != habit.lastHistoryRollDate else {
                                accumulator.update { $0.append(habit) }
                                continue
                            }

                            group.enter()
                            self.habitRepository.update(updated) { updateResult in
                                defer { group.leave() }
                                switch updateResult {
                                case .failure(let error):
                                    accumulator.record(error)
                                case .success(let saved):
                                    accumulator.update { $0.append(saved) }
                                }
                            }
                        }

                        group.notify(queue: .main) {
                            switch accumulator.result() {
                            case .failure(let firstError):
                                completion(.failure(firstError))
                            case .success(let updatedHabits):
                                completion(.success(updatedHabits.sorted { $0.createdAt < $1.createdAt }))
                            }
                        }
                    }
                }
            }
        }
    }
}
