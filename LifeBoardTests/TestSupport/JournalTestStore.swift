import Foundation
@testable import LifeBoard

/// A `JournalStore` over an in-memory repository, with its own scratch folder.
@MainActor
enum JournalTestStore {
    static func make(_ repository: any PhaseIIRepository, scratch: URL) throws -> JournalStore {
        JournalStore(
            repository: repository,
            derivedIndex: QuietJournalIndex(),
            reflectionRepository: try LocalWeeklyReflectionHistoryRepository(rootURL: scratch),
            proactiveRepository: try LocalProactiveReflectionRepository(rootURL: scratch)
        )
    }
}

private actor QuietJournalIndex: JournalDerivedIndexRepository {
    func rebuild(entries: [JournalEntrySnapshot]) async throws {}
    func upsert(entry: JournalEntrySnapshot) async throws {}
    func remove(entryID: UUID) async throws {}
    func search(query: String, limit: Int) async throws -> [JournalEvidenceReference] { [] }
    func invalidate() async throws {}
}
