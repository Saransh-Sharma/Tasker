import Foundation

/// One place search looks. It returns ranked hits and leaves order across
/// kinds to `SearchService`.
protocol SearchSource: Sendable {
    var kind: SearchKind { get }
    func hits(for query: SearchQuery) async throws -> [SearchHit]
}

/// Asks every source in scope at once and returns one list.
///
/// Typed text goes to the sources and nowhere else: no log, no analytics.
struct SearchService: Sendable {
    let sources: [any SearchSource]

    @MainActor
    func results(
        for query: SearchQuery,
        in scope: SearchScope,
        isJournalLocked: @MainActor () -> Bool
    ) async -> SearchResults {
        let wasLocked = isJournalLocked()
        let inScope = sources.filter { scope.includes($0.kind) }
        let asked = inScope.filter { $0.kind != .journal || wasLocked == false }
        let answers = await Self.answers(from: asked, to: query)

        var results = SearchResults(
            hits: Self.ordered(answers.flatMap { $0 ?? [] }),
            isIncomplete: answers.contains { $0 == nil }
        )
        // The journal can lock while the sources are still reading.
        if isJournalLocked() {
            results.removeJournal()
            results.showsLockedJournal = inScope.contains { $0.kind == .journal }
        }
        return results
    }

    /// One answer per source, in the order asked; nil where it couldn’t be read.
    private static func answers(from sources: [any SearchSource], to query: SearchQuery) async -> [[SearchHit]?] {
        await withTaskGroup(of: (index: Int, hits: [SearchHit]?).self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask { (index: index, hits: try? await source.hits(for: query)) }
            }
            var answers = [[SearchHit]?](repeating: nil, count: sources.count)
            for await answer in group { answers[answer.index] = answer.hits }
            return answers
        }
    }

    /// By rank, then kind; ties keep the order their source gave.
    static func ordered(_ hits: [SearchHit]) -> [SearchHit] {
        var seen = Set<String>()
        return hits.filter { seen.insert($0.id).inserted }
            .enumerated()
            .sorted { left, right in
                (left.element.rank.rawValue, left.element.kind.rawValue, left.offset)
                    < (right.element.rank.rawValue, right.element.kind.rawValue, right.offset)
            }
            .map(\.element)
    }
}
