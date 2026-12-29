import Foundation
import LifeBoardDomain
@testable import LifeBoard

/// The real pause and days-off store: habits in memory, days off in an
/// in-memory Track store.
struct HabitTimeOffFixture {
    let habits: HabitMemoryStore
    let ids: [UUID]
    let track: CoreDataTrackFoundationRepository
    let store: HabitTimeOffStore

    init(titles: [String], kind: HabitKind = .positive) async throws {
        let created = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        let records = titles.map { title in
            var habit = HabitLoggingFixture.habit(kind: kind, createdAt: created)
            habit.title = title
            return habit
        }
        ids = records.map(\.id)
        habits = HabitMemoryStore(records)
        let repository = try await TrackTestRepository.makePair().track
        track = repository
        let occurrences = OccurrenceMemoryStore([])
        let schedules = ScheduleMemoryStore()
        let recount = RecomputeHabitStreaksUseCase(
            habitRepository: habits, occurrenceRepository: occurrences,
            policies: { try await repository.fetchHabitResiliencePolicies() }, weekStartsOn: { .monday }
        )
        let maintain = MaintainHabitRuntimeUseCase(syncHabitScheduleUseCase: SyncHabitScheduleUseCase(
            habitRepository: habits, scheduleRepository: schedules,
            scheduleEngine: CoreSchedulingService(scheduleRepository: schedules, occurrenceRepository: occurrences),
            occurrenceRepository: occurrences, recomputeHabitStreaksUseCase: recount
        ))
        store = HabitTimeOffStore(
            habits: habits, daysOff: HabitDaysOffWriter(repository: repository),
            pauseHabit: PauseHabitUseCase(
                habitRepository: habits, scheduleRepository: schedules, maintainHabitRuntimeUseCase: maintain
            ),
            recount: recount
        )
    }

    func policy(of habitID: UUID) async throws -> HabitResiliencePolicy? {
        try await track.fetchHabitResiliencePolicies().first { $0.habitID == habitID }
    }

    func isPaused(_ habitID: UUID) -> Bool? { habits.all.first { $0.id == habitID }?.isPaused }
}
