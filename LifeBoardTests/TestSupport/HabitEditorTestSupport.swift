import Foundation
import LifeBoardDomain
@testable import LifeBoard

/// The real create and update use cases over stores in memory, one life area.
struct HabitEditorFixture {
    let area = LifeArea(name: "Health")
    let habits = HabitMemoryStore([])
    let schedules = ScheduleMemoryStore()
    let create: CreateHabitUseCase
    let update: UpdateHabitUseCase
    private let areas: LifeAreaMemoryStore
    private let projects = CalendarProjectRepositoryStub(projects: [])

    init() {
        let occurrences = OccurrenceMemoryStore([])
        let engine = CoreSchedulingService(scheduleRepository: schedules, occurrenceRepository: occurrences)
        let maintain = MaintainHabitRuntimeUseCase(syncHabitScheduleUseCase: SyncHabitScheduleUseCase(
            habitRepository: habits, scheduleRepository: schedules, scheduleEngine: engine,
            occurrenceRepository: occurrences,
            recomputeHabitStreaksUseCase: RecomputeHabitStreaksUseCase(
                habitRepository: habits, occurrenceRepository: occurrences, weekStartsOn: { .monday }
            )
        ))
        areas = LifeAreaMemoryStore([area])
        create = CreateHabitUseCase(
            habitRepository: habits, lifeAreaRepository: areas, projectRepository: projects,
            scheduleRepository: schedules, maintainHabitRuntimeUseCase: maintain
        )
        update = UpdateHabitUseCase(
            habitRepository: habits, scheduleRepository: schedules, scheduleEngine: engine,
            projectRepository: projects, lifeAreaRepository: areas, maintainHabitRuntimeUseCase: maintain
        )
    }

    @MainActor
    func composer() -> AddHabitViewModel {
        AddHabitViewModel(
            createHabitUseCase: create,
            manageLifeAreasUseCase: ManageLifeAreasUseCase(repository: areas),
            manageProjectsUseCase: ManageProjectsUseCase(projectRepository: projects)
        )
    }

    func save(_ request: UpdateHabitRequest) async throws -> HabitDefinitionRecord {
        try await withCheckedThrowingContinuation { continuation in
            update.execute(request: request) { continuation.resume(with: $0) }
        }
    }

    /// The habit as a screen reads it back.
    func savedDraft(of habit: HabitDefinitionRecord) throws -> HabitEditorDraft {
        let stored = habits.all.first { $0.id == habit.id } ?? habit
        let template = schedules.template(for: habit.id)
        let rules = template.map { schedules.rules(of: $0.id) } ?? []
        return HabitEditorDraft(row: HabitLibraryRow(
            habitID: stored.id, title: stored.title, kind: stored.kind, trackingMode: stored.trackingMode,
            cadence: HabitRuntimeSupport.cadence(from: template, rules: rules),
            lifeAreaID: stored.lifeAreaID, lifeAreaName: area.name, isPaused: false, isArchived: false,
            currentStreak: 0, bestStreak: 0,
            reminderWindowStart: template?.windowStart, reminderWindowEnd: template?.windowEnd,
            targetConfig: stored.targetConfig, scheduleAnchor: template?.anchorAt
        ))
    }
}

final class ScheduleMemoryStore: ScheduleRepositoryProtocol {
    private struct Stored {
        var templates: [ScheduleTemplateDefinition] = []
        var rules: [UUID: [ScheduleRuleDefinition]] = [:]
    }

    private let state = LockedTestState(Stored())

    func template(for habitID: UUID) -> ScheduleTemplateDefinition? {
        state.read().templates.first { $0.sourceID == habitID }
    }

    func rules(of templateID: UUID) -> [ScheduleRuleDefinition] { state.read().rules[templateID] ?? [] }

    func fetchTemplates(completion: @escaping @Sendable (Result<[ScheduleTemplateDefinition], Error>) -> Void) {
        completion(.success(state.read().templates))
    }

    func fetchRules(templateID: UUID, completion: @escaping @Sendable (Result<[ScheduleRuleDefinition], Error>) -> Void) {
        completion(.success(rules(of: templateID)))
    }

    func saveTemplate(_ template: ScheduleTemplateDefinition, completion: @escaping @Sendable (Result<ScheduleTemplateDefinition, Error>) -> Void) {
        state.withValue { stored in
            stored.templates.removeAll { $0.id == template.id }
            stored.templates.append(template)
        }
        completion(.success(template))
    }

    func deleteTemplate(id: UUID, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        state.withValue { stored in stored.templates.removeAll { $0.id == id } }
        completion(.success(()))
    }

    func replaceRules(templateID: UUID, rules: [ScheduleRuleDefinition], completion: @escaping @Sendable (Result<[ScheduleRuleDefinition], Error>) -> Void) {
        state.withValue { stored in stored.rules[templateID] = rules }
        completion(.success(rules))
    }

    func fetchExceptions(templateID: UUID, completion: @escaping @Sendable (Result<[ScheduleExceptionDefinition], Error>) -> Void) {
        completion(.success([]))
    }

    func saveException(_ exception: ScheduleExceptionDefinition, completion: @escaping @Sendable (Result<ScheduleExceptionDefinition, Error>) -> Void) {
        completion(.success(exception))
    }
}

private final class LifeAreaMemoryStore: LifeAreaRepositoryProtocol {
    private let areas: [LifeArea]

    init(_ areas: [LifeArea]) { self.areas = areas }

    func fetchAll(completion: @escaping @Sendable (Result<[LifeArea], Error>) -> Void) { completion(.success(areas)) }
    func create(_ area: LifeArea, completion: @escaping @Sendable (Result<LifeArea, Error>) -> Void) { completion(.success(area)) }
    func update(_ area: LifeArea, completion: @escaping @Sendable (Result<LifeArea, Error>) -> Void) { completion(.success(area)) }
    func delete(id: UUID, completion: @escaping @Sendable (Result<Void, Error>) -> Void) { completion(.success(())) }
}
