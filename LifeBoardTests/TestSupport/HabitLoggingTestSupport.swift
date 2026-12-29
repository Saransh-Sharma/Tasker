import Foundation
@testable import LifeBoard

/// The real resolve, reset and recount use cases over stores in memory.
struct HabitLoggingFixture {
    let habits: HabitMemoryStore
    let occurrences: OccurrenceMemoryStore
    let resolve: ResolveHabitOccurrenceUseCase
    let reset: ResetHabitOccurrenceUseCase
    let logAmount: LogHabitAmountUseCase
    let recompute: RecomputeHabitStreaksUseCase
    let resolveOther: ResolveOccurrenceUseCase

    init(habits: [HabitDefinitionRecord], occurrences: [OccurrenceDefinition]) {
        let habitStore = HabitMemoryStore(habits)
        let occurrenceStore = OccurrenceMemoryStore(occurrences)
        let recompute = RecomputeHabitStreaksUseCase(
            habitRepository: habitStore, occurrenceRepository: occurrenceStore, weekStartsOn: { .monday }
        )
        let xp = GamificationService(repository: SilentGamificationRepository())
        let resolve = ResolveHabitOccurrenceUseCase(
            habitRepository: habitStore, scheduleRepository: EmptyScheduleRepository(), occurrenceRepository: occurrenceStore,
            scheduleEngine: OccurrenceMemoryEngine(store: occurrenceStore), recomputeHabitStreaksUseCase: recompute, gamificationEngine: xp
        )
        let reset = ResetHabitOccurrenceUseCase(
            habitRepository: habitStore, occurrenceRepository: occurrenceStore,
            recomputeHabitStreaksUseCase: recompute, gamificationEngine: xp
        )
        self.recompute = recompute
        resolveOther = ResolveOccurrenceUseCase(engine: OccurrenceMemoryEngine(store: occurrenceStore))
        self.habits = habitStore
        self.occurrences = occurrenceStore
        self.resolve = resolve
        self.reset = reset
        logAmount = LogHabitAmountUseCase(
            habitRepository: habitStore, occurrenceRepository: occurrenceStore, resolveUseCase: resolve, resetUseCase: reset
        )
    }

    static func habit(target: HabitTarget? = nil, kind: HabitKind = .positive, createdAt: Date) -> HabitDefinitionRecord {
        var habit = HabitDefinitionRecord(
            id: UUID(), lifeAreaID: UUID(), title: "Read", habitType: "check_in", kindRaw: kind.rawValue,
            trackingModeRaw: HabitTrackingMode.dailyCheckIn.rawValue, createdAt: createdAt, updatedAt: createdAt
        )
        habit.targetConfig = target.map { HabitTargetConfig(target: $0) }
        return habit
    }

    static func occurrence(of habit: HabitDefinitionRecord, on date: Date, _ state: OccurrenceState, amount: Double? = nil) -> OccurrenceDefinition {
        OccurrenceDefinition(
            id: UUID(), occurrenceKey: "k\(date.timeIntervalSince1970)", scheduleTemplateID: UUID(), sourceType: .habit,
            sourceID: habit.id, scheduledAt: date, dueAt: date, state: state, isGenerated: true,
            createdAt: date, updatedAt: date, recordedValue: amount
        )
    }
}

final class HabitMemoryStore: HabitRepositoryProtocol {
    private let state: LockedTestState<[HabitDefinitionRecord]>
    var all: [HabitDefinitionRecord] { state.read() }

    init(_ habits: [HabitDefinitionRecord]) { state = LockedTestState(habits) }

    func fetchAll(completion: @escaping @Sendable (Result<[HabitDefinitionRecord], Error>) -> Void) { completion(.success(all)) }

    func fetchByID(id: UUID, completion: @escaping @Sendable (Result<HabitDefinitionRecord?, Error>) -> Void) {
        completion(.success(all.first { $0.id == id }))
    }

    func create(_ habit: HabitDefinitionRecord, completion: @escaping @Sendable (Result<HabitDefinitionRecord, Error>) -> Void) {
        update(habit, completion: completion)
    }

    func update(_ habit: HabitDefinitionRecord, completion: @escaping @Sendable (Result<HabitDefinitionRecord, Error>) -> Void) {
        state.withValue { habits in
            habits.removeAll { $0.id == habit.id }
            habits.append(habit)
        }
        completion(.success(habit))
    }

    func delete(id: UUID, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        state.withValue { habits in habits.removeAll { $0.id == id } }
        completion(.success(()))
    }
}

final class OccurrenceMemoryStore: OccurrenceRepositoryProtocol {
    private let state: LockedTestState<[OccurrenceDefinition]>
    var all: [OccurrenceDefinition] { state.read() }

    init(_ occurrences: [OccurrenceDefinition]) { state = LockedTestState(occurrences) }

    func change(id: UUID, _ change: (inout OccurrenceDefinition) -> Void) {
        state.withValue { occurrences in
            for index in occurrences.indices where occurrences[index].id == id { change(&occurrences[index]) }
        }
    }

    func fetchInRange(start: Date, end: Date, completion: @escaping @Sendable (Result<[OccurrenceDefinition], Error>) -> Void) {
        completion(.success(all.filter { $0.scheduledAt >= start && $0.scheduledAt <= end }))
    }

    func fetchByID(id: UUID, completion: @escaping @Sendable (Result<OccurrenceDefinition?, Error>) -> Void) {
        completion(.success(all.first { $0.id == id }))
    }

    func fetchLatestForHabit(habitID: UUID, on date: Date, completion: @escaping @Sendable (Result<OccurrenceDefinition?, Error>) -> Void) {
        completion(.success(all.last { $0.sourceID == habitID && Calendar.current.isDate($0.scheduledAt, inSameDayAs: date) }))
    }

    func saveOccurrences(_ occurrences: [OccurrenceDefinition], completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        state.withValue { stored in
            for occurrence in occurrences {
                stored.removeAll { $0.id == occurrence.id }
                stored.append(occurrence)
            }
        }
        completion(.success(()))
    }

    func resolve(_ resolution: OccurrenceResolutionDefinition, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        completion(.success(()))
    }

    func deleteOccurrences(ids: [UUID], completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        state.withValue { stored in stored.removeAll { ids.contains($0.id) } }
        completion(.success(()))
    }

    func setRecordedValue(occurrenceID: UUID, value: Double?, updatedAt: Date, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        change(id: occurrenceID) { $0.recordedValue = value }
        completion(.success(()))
    }
}

private final class OccurrenceMemoryEngine: SchedulingEngineProtocol {
    private let store: OccurrenceMemoryStore

    init(store: OccurrenceMemoryStore) { self.store = store }

    func generateOccurrences(windowStart: Date, windowEnd: Date, sourceFilter: ScheduleSourceType?, completion: @escaping @Sendable (Result<[OccurrenceDefinition], Error>) -> Void) {
        completion(.success([]))
    }

    func resolveOccurrence(id: UUID, resolution: OccurrenceResolutionType, actor: OccurrenceActor, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        let state: OccurrenceState = switch resolution {
        case .completed: .completed
        case .skipped, .deferred: .skipped
        case .missed: .missed
        case .lapsed: .failed
        }
        store.change(id: id) { $0.state = state }
        completion(.success(()))
    }

    func rebuildFutureOccurrences(templateID: UUID, effectiveFrom: Date, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        completion(.success(()))
    }

    func applyScheduleException(templateID: UUID, occurrenceKey: String, action: ScheduleExceptionAction, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        completion(.success(()))
    }
}

private final class EmptyScheduleRepository: ScheduleRepositoryProtocol {
    func fetchTemplates(completion: @escaping @Sendable (Result<[ScheduleTemplateDefinition], Error>) -> Void) { completion(.success([])) }
    func fetchRules(templateID: UUID, completion: @escaping @Sendable (Result<[ScheduleRuleDefinition], Error>) -> Void) { completion(.success([])) }
    func saveTemplate(_ template: ScheduleTemplateDefinition, completion: @escaping @Sendable (Result<ScheduleTemplateDefinition, Error>) -> Void) { completion(.success(template)) }
    func deleteTemplate(id: UUID, completion: @escaping @Sendable (Result<Void, Error>) -> Void) { completion(.success(())) }
    func replaceRules(templateID: UUID, rules: [ScheduleRuleDefinition], completion: @escaping @Sendable (Result<[ScheduleRuleDefinition], Error>) -> Void) { completion(.success(rules)) }
    func fetchExceptions(templateID: UUID, completion: @escaping @Sendable (Result<[ScheduleExceptionDefinition], Error>) -> Void) { completion(.success([])) }
    func saveException(_ exception: ScheduleExceptionDefinition, completion: @escaping @Sendable (Result<ScheduleExceptionDefinition, Error>) -> Void) { completion(.success(exception)) }
}

private final class SilentGamificationRepository: GamificationRepositoryProtocol {
    func fetchProfile(completion: @escaping @Sendable (Result<GamificationSnapshot?, Error>) -> Void) { completion(.success(nil)) }
    func saveProfile(_ profile: GamificationSnapshot, completion: @escaping @Sendable (Result<Void, Error>) -> Void) { completion(.success(())) }
    func fetchXPEvents(completion: @escaping @Sendable (Result<[XPEventDefinition], Error>) -> Void) { completion(.success([])) }
    func fetchXPEvents(from startDate: Date, to endDate: Date, completion: @escaping @Sendable (Result<[XPEventDefinition], Error>) -> Void) { completion(.success([])) }
    func saveXPEvent(_ event: XPEventDefinition, completion: @escaping @Sendable (Result<Void, Error>) -> Void) { completion(.success(())) }
    func hasXPEvent(idempotencyKey: String, completion: @escaping @Sendable (Result<Bool, Error>) -> Void) { completion(.success(false)) }
    func fetchAchievementUnlocks(completion: @escaping @Sendable (Result<[AchievementUnlockDefinition], Error>) -> Void) { completion(.success([])) }
    func saveAchievementUnlock(_ unlock: AchievementUnlockDefinition, completion: @escaping @Sendable (Result<Void, Error>) -> Void) { completion(.success(())) }
    func fetchDailyAggregate(dateKey: String, completion: @escaping @Sendable (Result<DailyXPAggregateDefinition?, Error>) -> Void) { completion(.success(nil)) }
    func saveDailyAggregate(_ aggregate: DailyXPAggregateDefinition, completion: @escaping @Sendable (Result<Void, Error>) -> Void) { completion(.success(())) }
    func fetchDailyAggregates(from startDateKey: String, to endDateKey: String, completion: @escaping @Sendable (Result<[DailyXPAggregateDefinition], Error>) -> Void) { completion(.success([])) }
    func createFocusSession(_ session: FocusSessionDefinition, completion: @escaping @Sendable (Result<Void, Error>) -> Void) { completion(.success(())) }
    func updateFocusSession(_ session: FocusSessionDefinition, completion: @escaping @Sendable (Result<Void, Error>) -> Void) { completion(.success(())) }
    func fetchFocusSessions(from startDate: Date, to endDate: Date, completion: @escaping @Sendable (Result<[FocusSessionDefinition], Error>) -> Void) { completion(.success([])) }
}
