import XCTest
@testable import LifeBoard

@MainActor
final class SearchScopeTests: XCTestCase {
    func testScopesCoverEveryKindOnce() {
        XCTAssertEqual(SearchScope.allCases.map(\.title), ["All", "Tasks", "Habits", "Notes", "More"])
        for kind in SearchKind.allCases {
            XCTAssertTrue(SearchScope.all.includes(kind))
            XCTAssertEqual(SearchScope.allCases.filter { $0 != .all && $0.includes(kind) }.count, 1, "\(kind)")
        }
    }

    func testAScopeAsksOnlyItsOwnSources() async throws {
        let sources = SearchKind.allCases.map { StubSearchSource(kind: $0, found: [SearchTestSupport.hit("\($0)", $0)]) }
        let service = SearchService(sources: sources)
        let query = try SearchTestSupport.query("bank")

        let notes = await service.results(for: query, in: .notes, isJournalLocked: { true })
        XCTAssertEqual(notes.hits.map(\.kind), [.note])
        XCTAssertFalse(notes.showsLockedJournal, "The journal is not in this scope")
        let taskReads = await sources[0].calls.count
        XCTAssertEqual(taskReads, 0)

        let more = await service.results(for: query, in: .more, isJournalLocked: { false })
        XCTAssertEqual(Set(more.hits.map(\.kind)), [.project, .moment, .journal, .setting])
    }

    func testRowsReadKindThenFact() async throws {
        let project = Project(name: "Bank admin")
        let source = ProjectSearchSource(projects: { [project] }, openTasks: { [project.id: 6] })
        let hits = try await source.hits(for: try SearchTestSupport.query("bank"))
        XCTAssertEqual(hits.map(\.detail), ["project · 6 tasks"])

        let settings = try await SettingSearchSource().hits(for: try SearchTestSupport.query("quiet"))
        XCTAssertEqual(settings.first?.title, "Quiet hours")
        XCTAssertEqual(settings.first?.detail, "setting · Notifications")
        XCTAssertEqual(settings.first?.route, .settingsDetail(.reminders))
    }

    func testEachScopeNamesItselfWhenEmpty() {
        XCTAssertEqual(SearchScope.all.emptyTitle, "No results")
        XCTAssertEqual(SearchScope.habits.emptyTitle, "No results in Habits")
    }

    func testOneCharacterShowsNothingAndTwoSearch() async throws {
        let model = try makeModel()
        model.update(text: "b")
        XCTAssertNil(model.running)
        XCTAssertNil(model.results)

        model.update(text: "ba")
        await model.running?.value
        XCTAssertEqual(model.results?.hits.count, 2)

        model.choose(.habits)
        await model.running?.value
        XCTAssertEqual(model.results?.hits.map(\.kind), [.habit])

        model.update(text: "")
        XCTAssertNil(model.results)
    }

    func testAMissingServiceIsAnErrorAndNotAnEmptyList() async throws {
        let model = SearchModel(
            service: nil, store: try SearchTestSupport.recents(), typingPause: .zero,
            isJournalLocked: { false }, unlock: { false }
        )
        model.update(text: "bank")
        await model.running?.value
        XCTAssertEqual(model.results?.isIncomplete, true)
    }

    func testRecentsKeepFiveAndClear() throws {
        let store = try SearchTestSupport.recents()
        let model = try makeModel(store: store)
        for text in ["one", "two", "three", "four", "five", "six"] {
            model.update(text: text)
            model.submit()
        }
        XCTAssertEqual(store.load(), ["six", "five", "four", "three", "two"])
        model.clearRecents()
        XCTAssertEqual(model.recents, [])
        XCTAssertEqual(store.load(), [])
    }

    func testSearchOpensOverTheTabInFront() throws {
        let router = AppRouter(
            defaults: try XCTUnwrap(UserDefaults(suiteName: "search.router.\(UUID().uuidString)"))
        )
        router.select(.track)
        router.openSearch()
        router.openSearch()
        XCTAssertEqual(router.path(for: .track), [.search])
        XCTAssertEqual(AppRoute.search.screenMode, .utility)
    }

    private func makeModel(store: SearchRecentsStore? = nil) throws -> SearchModel {
        SearchModel(
            service: SearchService(sources: [
                StubSearchSource(kind: .task, found: [SearchTestSupport.hit("Bank")]),
                StubSearchSource(kind: .habit, found: [SearchTestSupport.hit("Bank habit", .habit)])
            ]),
            store: try store ?? SearchTestSupport.recents(), typingPause: .zero,
            isJournalLocked: { false }, unlock: { false }
        )
    }
}
