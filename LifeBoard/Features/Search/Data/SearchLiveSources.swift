import CoreData
import Foundation
import LifeBoardDomain

/// The app’s own stores behind each source.
enum SearchLiveSources {
    @MainActor
    static func service(
        coordinator: UseCaseCoordinator,
        container: NSPersistentContainer,
        records: any PhaseIIRepository
    ) -> SearchService {
        let engine = HomeSearchAnswers(
            engine: HomeSearchEngineAdapter(viewModel: HomeSearchViewModel(useCaseCoordinator: coordinator))
        )
        let habits = CoreDataHabitRuntimeReadRepository(container: container)
        let moments = CoreDataLifeMomentRepository(container: container)
        let projects = coordinator.projectRepository
        let readModel = coordinator.taskReadModelRepository
        let noteIndex = try? LocalKnowledgeSearchIndex()

        return SearchService(sources: [
            TaskSearchSource(find: { try await engine.tasks(matching: $0) }),
            HabitSearchSource(habits: {
                try await value { habits.fetchHabitLibrary(includeArchived: false, completion: $0) }
            }),
            NoteSearchSource(
                notes: { try await records.fetchKnowledgeNotes(search: nil, spaceID: nil) },
                indexed: { text in
                    let found = try? await noteIndex?.search(text, limit: 1_000)
                    return Set((found ?? []).map(\.noteID))
                }
            ),
            ProjectSearchSource(
                projects: { try await value { projects.fetchAllProjects(completion: $0) } },
                openTasks: {
                    guard let readModel else { return nil }
                    return try? await value { readModel.fetchProjectTaskCounts(includeCompleted: false, completion: $0) }
                }
            ),
            MomentSearchSource(moments: { try await moments.moments(includeArchived: false) }),
            JournalSearchSource(find: { try await records.fetchJournalDays(search: $0, starredOnly: false, mood: nil) }),
            SettingSearchSource()
        ])
    }

    private static func value<Value: Sendable>(
        _ start: (@escaping @Sendable (Result<Value, any Error>) -> Void) -> Void
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            start { continuation.resume(with: $0) }
        }
    }
}
