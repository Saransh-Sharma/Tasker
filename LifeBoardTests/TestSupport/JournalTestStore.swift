import Foundation
@testable import LifeBoard

/// A `JournalStore` over an in-memory repository, with its own scratch folder.
/// Recently deleted and the per-day drafts live there too, never in the app's.
@MainActor
enum JournalTestStore {
    static func make(
        _ repository: any PhaseIIRepository,
        scratch: URL,
        index: any JournalDerivedIndexRepository = QuietJournalIndex(),
        clock: @escaping @MainActor () -> Date = { Date() }
    ) throws -> JournalStore {
        let store = JournalStore(
            repository: repository,
            derivedIndex: index,
            reflectionRepository: try LocalWeeklyReflectionHistoryRepository(rootURL: scratch),
            proactiveRepository: try LocalProactiveReflectionRepository(rootURL: scratch)
        )
        store.trash = JournalTrash(directory: scratch.appendingPathComponent("Trash", isDirectory: true), clock: clock)
        store.dayDrafts = JournalDayDrafts(directory: scratch.appendingPathComponent("Drafts", isDirectory: true))
        return store
    }
}

actor QuietJournalIndex: JournalDerivedIndexRepository {
    func rebuild(entries: [JournalEntrySnapshot]) async throws {}
    func upsert(entry: JournalEntrySnapshot) async throws {}
    func remove(entryID: UUID) async throws {}
    func search(query: String, limit: Int) async throws -> [JournalEvidenceReference] { [] }
    func invalidate() async throws {}
}
