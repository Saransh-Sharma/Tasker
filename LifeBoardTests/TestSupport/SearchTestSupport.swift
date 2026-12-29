import Foundation
import XCTest
@testable import LifeBoard

/// A source that answers with what it was given and counts the questions.
actor SearchCallCounter {
    private(set) var count = 0
    func add() { count += 1 }
}

struct StubSearchSource: SearchSource {
    let kind: SearchKind
    var found: [SearchHit] = []
    var error: (any Error)?
    var calls = SearchCallCounter()

    func hits(for query: SearchQuery) async throws -> [SearchHit] {
        await calls.add()
        if let error { throw error }
        return found
    }
}

enum SearchTestSupport {
    static func hit(_ title: String, _ kind: SearchKind = .task, rank: SearchRank = .title) -> SearchHit {
        SearchHit(kind: kind, recordID: title, title: title, fact: nil, rank: rank, route: .taskDetail(UUID()))
    }

    static func query(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws -> SearchQuery {
        try XCTUnwrap(SearchQuery(text), file: file, line: line)
    }

    static func note(
        _ title: String, body: String = "", lock: KnowledgeNoteLockPolicy? = nil, state: KnowledgeNoteState? = nil
    ) -> KnowledgeNoteValue {
        let id = UUID()
        return KnowledgeNoteValue(
            id: id, spaceID: UUID(), title: title,
            blocks: [KnowledgeBlockValue(noteID: id, text: body)], state: state, lockPolicy: lock
        )
    }

    /// Defaults of their own, so a test never touches the app’s recents.
    @MainActor
    static func recents() throws -> SearchRecentsStore {
        SearchRecentsStore(defaults: try XCTUnwrap(UserDefaults(suiteName: "search.tests.\(UUID().uuidString)")))
    }
}
