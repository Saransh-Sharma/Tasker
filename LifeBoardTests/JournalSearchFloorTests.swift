import LifeBoardDomain
import JournalFeature
import XCTest
@testable import LifeBoard

final class JournalSearchFloorTests: XCTestCase {
    private let lexicalHits = [
        LexicalHit(chunkID: "entity", reason: .entity),
        LexicalHit(chunkID: "word", reason: .meaning),
        LexicalHit(chunkID: "exact", reason: .exact)
    ]

    func testEntityAndWordHitsNeedTheFloor() {
        XCTAssertEqual(
            ids(vector: [0.1, 0.995], minimum: 0.42), ["exact"],
            "Sharing a word or topic is not enough to skip the floor"
        )
        XCTAssertEqual(ids(vector: [0.9, 0.436], minimum: 0.42), ["entity", "word", "exact"])
    }

    func testNoFloorKeepsEverything() {
        XCTAssertEqual(ids(vector: [0.1, 0.995], minimum: nil), ["entity", "word", "exact"])
    }

    /// Every chunk gets the same vector; the query vector is [1, 0], so the
    /// first component is close to the semantic score.
    private func ids(vector: [Float], minimum: Double?) -> Set<String> {
        let chunks = lexicalHits.map { chunk($0.chunkID, vector) }
        return Set(HybridMemorySearchService.search(
            query: "sleep", chunks: chunks, queryVector: [1, 0],
            lexicalHits: lexicalHits, minimumSimilarity: minimum
        ).map(\.chunk.id))
    }

    private func chunk(_ id: String, _ vector: [Float]) -> MemoryChunk {
        MemoryChunk(id: id, entryID: UUID(), chunkIndex: 0, date: Date(), mood: nil, textHash: id, entryTextHash: id,
                    characterStart: 0, characterEnd: 1, entities: [], topics: [], embeddingModelID: "test",
                    embeddingRevision: 1, embeddingDimension: 2, language: "en", vector: vector, isStarred: false)
    }
}
