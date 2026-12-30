import XCTest
@testable import LifeBoard

@MainActor
final class SearchRankingTests: XCTestCase {
    func testAQueryNeedsTwoCharacters() {
        XCTAssertNil(SearchQuery("b"))
        XCTAssertNil(SearchQuery(" b "))
        XCTAssertNotNil(SearchQuery("ba"))
    }

    func testTitleRanksAboveBodyAndOpenAboveDone() throws {
        let query = try SearchTestSupport.query("bank")
        XCTAssertEqual(query.rank(title: "Bank visit"), .titleStart)
        XCTAssertEqual(query.rank(title: "Call bank"), .title)
        XCTAssertEqual(query.rank(title: "Errands", body: [nil, "Go to the BANK"]), .body)
        XCTAssertEqual(query.rank(title: "Call bank", isDone: true), .doneTitle)
        XCTAssertEqual(query.rank(title: "Errands", body: ["bank"], isDone: true), .doneBody)
        XCTAssertNil(query.rank(title: "Errands", body: ["shop"]))
        XCTAssertEqual(
            [SearchRank.doneBody, .doneTitle, .body, .title, .titleStart].sorted(),
            [.titleStart, .title, .body, .doneTitle, .doneBody]
        )
    }

    func testEveryWordCountsAndAccentsDoNot() throws {
        let query = try SearchTestSupport.query("cafe rent")
        XCTAssertEqual(query.rank(title: "Rent for the Café"), .title)
        XCTAssertEqual(query.rank(title: "Café", body: ["Pay rent"]), .body)
        XCTAssertNil(query.rank(title: "Café"))
    }

    func testTasksRankDoneBelowOpenAndNotesBelowTitles() async throws {
        let tasks = [
            TaskDefinition(title: "Pay bank", isComplete: true),
            TaskDefinition(title: "Errands", details: "Stop at the bank"),
            TaskDefinition(title: "Call bank")
        ]
        let results = await service([TaskSearchSource(find: { _ in tasks })])
        XCTAssertEqual(results.hits.map(\.title), ["Call bank", "Errands", "Pay bank"])
        XCTAssertEqual(results.hits.first?.route, .taskDetail(tasks[2].id))
    }

    func testKindsMixByRankFirst() async {
        let results = await service([
            StubSearchSource(kind: .setting, found: [SearchTestSupport.hit("Setting", .setting, rank: .title)]),
            StubSearchSource(kind: .task, found: [
                SearchTestSupport.hit("Body", rank: .body), SearchTestSupport.hit("Task", rank: .title)
            ]),
            StubSearchSource(kind: .note, found: [SearchTestSupport.hit("Note", .note, rank: .titleStart)])
        ])
        XCTAssertEqual(results.hits.map(\.title), ["Note", "Task", "Setting", "Body"])
    }

    func testTheSameRecordShowsOnce() {
        let hit = SearchTestSupport.hit("Call bank")
        XCTAssertEqual(SearchService.ordered([hit, hit]), [hit])
    }

    func testOneBrokenSourceKeepsTheOthersAndSaysSo() async {
        let results = await service([
            StubSearchSource(kind: .task, found: [SearchTestSupport.hit("Call bank")]),
            StubSearchSource(kind: .note, error: CocoaError(.fileReadUnknown))
        ])
        XCTAssertEqual(results.hits.map(\.title), ["Call bank"])
        XCTAssertTrue(results.isIncomplete)
    }

    // MARK: Facts

    func testTaskFacts() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        func at(_ day: Int, _ hour: Int = 0) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)))
        }
        let now = try at(12, 9)
        func fact(_ task: TaskDefinition) -> String? {
            // The formatter puts a narrow space before "PM".
            SearchFacts.task(task, now: now, calendar: calendar)?.replacingOccurrences(of: "\u{202F}", with: " ")
        }

        XCTAssertEqual(fact(TaskDefinition(title: "A", dueDate: try at(13, 15))), "Tomorrow 3:00 PM")
        XCTAssertEqual(fact(TaskDefinition(title: "A", dueDate: try at(13))), "Tomorrow")
        XCTAssertEqual(fact(TaskDefinition(title: "A", dueDate: try at(9))), "3 days old")
        XCTAssertEqual(fact(TaskDefinition(projectName: "Home", title: "A")), "Home")
        XCTAssertEqual(
            fact(TaskDefinition(title: "A", isComplete: true, dateCompleted: try at(11, 8))), "Done Dec 11"
        )
        XCTAssertEqual(SearchFacts.note(editedAt: try at(1), now: now, calendar: calendar), "Edited Dec 1")
    }

    func testCountFacts() {
        XCTAssertNil(SearchFacts.project(openTasks: nil))
        XCTAssertEqual(SearchFacts.project(openTasks: 0), "No tasks")
        XCTAssertEqual(SearchFacts.project(openTasks: 1), "1 task")
        XCTAssertEqual(SearchFacts.project(openTasks: 6), "6 tasks")
        XCTAssertEqual(SearchFacts.moment(daysAway: nil), "Past")
        XCTAssertEqual(SearchFacts.moment(daysAway: 12), "12 days")
    }

    private func service(_ sources: [any SearchSource]) async -> SearchResults {
        guard let query = SearchQuery("bank") else { return SearchResults() }
        return await SearchService(sources: sources).results(for: query, in: .all, isJournalLocked: { false })
    }
}
