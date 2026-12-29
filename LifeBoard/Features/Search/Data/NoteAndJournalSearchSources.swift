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

/// Journal days. `SearchService` asks only while the journal is unlocked.
struct JournalSearchSource: SearchSource {
    let kind = SearchKind.journal
    let find: @Sendable (_ text: String) async throws -> [JournalDayValue]

    func hits(for query: SearchQuery) async throws -> [SearchHit] {
        try await find(query.text).map { day in
            let date = SearchFacts.date(day.day)
            let title = day.summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let entries = day.blocks.filter {
                $0.text?.isEmpty == false && JournalMoodReasons.isEncoded($0.text) == false
            }
            return SearchHit(
                kind: .journal,
                recordID: day.id.uuidString,
                title: title.isEmpty ? date : title,
                fact: title.isEmpty ? SearchFacts.entries(entries.count) : date,
                rank: query.rank(title: title) ?? .body,
                route: .journalDay(day.id)
            )
        }
    }
}
