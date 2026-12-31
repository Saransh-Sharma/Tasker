import XCTest
@testable import LifeBoard

@MainActor
final class SearchPrivacyTests: XCTestCase {
    func testALockedJournalIsNeverReadAndShowsOneRowWithNoCount() async throws {
        let journal = StubSearchSource(kind: .journal, found: [
            SearchTestSupport.hit("Bank worry", .journal), SearchTestSupport.hit("Bank again", .journal)
        ])
        let service = SearchService(sources: [journal])

        let results = await service.results(
            for: try SearchTestSupport.query("bank"), in: .all, isJournalLocked: { true }
        )

        XCTAssertEqual(results, SearchResults(showsLockedJournal: true))
        let reads = await journal.calls.count
        XCTAssertEqual(reads, 0)
    }

    func testTheLockedRowIsTheSameWithAndWithoutAMatch() async throws {
        let query = try SearchTestSupport.query("bank")
        let matching = SearchService(sources: [
            StubSearchSource(kind: .journal, found: [SearchTestSupport.hit("Bank", .journal)])
        ])
        let empty = SearchService(sources: [StubSearchSource(kind: .journal)])

        let withMatch = await matching.results(for: query, in: .all, isJournalLocked: { true })
        let without = await empty.results(for: query, in: .all, isJournalLocked: { true })
        XCTAssertEqual(withMatch, without)
    }

    func testAJournalThatLocksDuringTheSearchIsDropped() async throws {
        let checks = Checks()
        let service = SearchService(sources: [
            StubSearchSource(kind: .journal, found: [SearchTestSupport.hit("Bank", .journal)])
        ])
        let results = await service.results(
            for: try SearchTestSupport.query("bank"), in: .all,
            isJournalLocked: { checks.count += 1; return checks.count > 1 }
        )
        XCTAssertTrue(results.hits.isEmpty)
        XCTAssertTrue(results.showsLockedJournal)
    }

    func testUnlockedJournalIsADestinationOnly() async throws {
        let service = SearchService(sources: [JournalSearchSource()])
        let results = await service.results(
            for: try SearchTestSupport.query("bank"), in: .more, isJournalLocked: { false }
        )
        XCTAssertTrue(results.hits.isEmpty)
        XCTAssertFalse(results.showsLockedJournal)
        let navigation = await service.results(
            for: try SearchTestSupport.query("Journal"), in: .more, isJournalLocked: { false }
        )
        XCTAssertEqual(navigation.hits.first?.route, .journalSearch)
    }

    func testALockedNoteIsNotMatchedOnItsTextOrTitle() async throws {
        let open = SearchTestSupport.note("Errands", body: "Visit the bank")
        let locked = SearchTestSupport.note("Bank codes", body: "bank 1234", lock: .deviceAuthentication)
        let trashed = SearchTestSupport.note("Bank", state: .trashed)
        let notes = [open, locked, trashed]
        // An index that still remembers the locked note from before it locked.
        let source = NoteSearchSource(notes: { notes }, indexed: { _ in Set(notes.map(\.id)) })

        let hits = try await source.hits(for: try SearchTestSupport.query("bank"))
        XCTAssertEqual(hits.map(\.title), ["Errands"])
        XCTAssertEqual(hits.map(\.rank), [.body])
    }

    func testASensitiveMomentIsNotMatchedOnItsNote() async throws {
        let sensitive = try LifeMoment(
            title: "Appointment", kind: .countdown, eventDate: Date(), note: "bank", sensitivity: .privateSensitive
        )
        let standard = try LifeMoment(title: "Trip", kind: .countdown, eventDate: Date(), note: "bank")
        let source = MomentSearchSource(moments: { [sensitive, standard] })
        let hits = try await source.hits(for: try SearchTestSupport.query("bank"))
        XCTAssertEqual(hits.map(\.title), ["Trip"])
    }

    func testLockingRemovesJournalRowsAtOnce() async throws {
        let lock = Lock()
        let model = SearchModel(
            service: SearchService(sources: [
                StubSearchSource(kind: .journal, found: [SearchTestSupport.hit("Bank", .journal)])
            ]),
            store: try SearchTestSupport.recents(), typingPause: .zero,
            isJournalLocked: { lock.isClosed }, unlock: { false }
        )
        model.update(text: "bank")
        await model.running?.value
        XCTAssertEqual(model.results?.hits.count, 1)

        lock.isClosed = true
        model.journalAccessChanged()
        XCTAssertEqual(model.results?.hits.count, 0)
        await model.running?.value
        XCTAssertEqual(model.results?.showsLockedJournal, true)
    }

    func testAFailedUnlockKeepsTheRowAndSaysSo() async throws {
        let model = SearchModel(
            service: nil, store: try SearchTestSupport.recents(), isJournalLocked: { true }, unlock: { false }
        )
        await model.unlockJournal()
        XCTAssertTrue(model.couldNotUnlock)
    }

    func testWordsThatFoundJournalTextAreNotKept() async throws {
        let store = try SearchTestSupport.recents()
        let journalHit = SearchTestSupport.hit("Bank", .journal)
        let model = SearchModel(
            service: SearchService(sources: [StubSearchSource(kind: .journal, found: [journalHit])]),
            store: store, typingPause: .zero, isJournalLocked: { false }, unlock: { true }
        )
        model.update(text: "bank")
        await model.running?.value
        model.submit()
        model.didOpen(journalHit)
        XCTAssertEqual(store.load(), [])
    }

    private final class Checks { var count = 0 }
    private final class Lock { var isClosed = false }
}
