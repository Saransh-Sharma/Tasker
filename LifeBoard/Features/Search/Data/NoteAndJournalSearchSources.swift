import Foundation
import LifeBoardDomain

/// Notes, matched by the Notes screen’s own query and its own index. The index
/// adds tags and attachment text; the query covers notes it has not read yet.
struct NoteSearchSource: SearchSource {
    let kind = SearchKind.note
    let notes: @Sendable () async throws -> [KnowledgeNoteValue]
    let indexed: @Sendable (_ text: String) async -> Set<UUID>

    func hits(for query: SearchQuery) async throws -> [SearchHit] {
        // Locked notes leave before anything is compared. A synced lock can
        // also reach this device before the index forgets the note.
        let open = try await notes().filter {
            $0.resolvedLockPolicy == .unlocked && $0.resolvedState == .active
        }
        let matched = Set(KnowledgeNoteQuery(searchText: query.text).apply(to: open).map(\.id))
            .union(await indexed(query.text))
        return open.filter { matched.contains($0.id) }.map { note in
            SearchHit(
                kind: .note,
                recordID: note.id.uuidString,
                title: note.displayTitle,
                fact: SearchFacts.note(editedAt: note.updatedAt),
                rank: query.rank(title: note.title) ?? .body,
                route: .note(note.id)
            )
        }
    }
}

/// Global search can open Journal. Only Journal's own library reads entries.
struct JournalSearchSource: SearchSource {
    let kind = SearchKind.journal

    func hits(for query: SearchQuery) async throws -> [SearchHit] {
        let title = String(localized: "Journal")
        guard let rank = query.rank(title: title) else { return [] }
        return [SearchHit(kind: .journal, recordID: "library", title: title,
                          fact: nil, rank: rank, route: .journalSearch)]
    }
}
