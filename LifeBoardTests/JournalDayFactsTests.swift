import XCTest
@testable import LifeBoard

final class JournalDayFactsTests: XCTestCase {
    func testFactsBecomePlainSentencesToEdit() {
        let facts = JournalDayFacts(tasksDone: ["Send the lease", "Call mom"], habitsDone: ["Read"], focusMinutes: 50)
        XCTAssertEqual(facts.entryText, "Finished Send the lease, Call mom.\nKept up Read.\nFocused for 50 min.\n\n")
    }

    func testAnEmptyDaySaysNothing() {
        XCTAssertTrue(JournalDayFacts().isEmpty)
        XCTAssertEqual(JournalDayFacts().entryText, "")
        XCTAssertTrue(JournalDayFacts().lines.isEmpty)
    }

    func testALongDayIsShortened() {
        let facts = JournalDayFacts(tasksDone: (1...7).map { "Task \($0)" })
        XCTAssertEqual(facts.lines.map(\.text), ["Finished Task 1, Task 2, Task 3, Task 4 and 3 more"])
    }

    @MainActor
    func testOnlySearchOpensTheLibraryAndOnlyOnce() throws {
        let suite = "JournalDayFactsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let router = AppRouter(defaults: defaults)

        XCTAssertFalse(router.takeJournalLibraryRequest())
        router.openJournalLibrary(in: .home)
        XCTAssertTrue(router.takeJournalLibraryRequest())
        XCTAssertFalse(router.takeJournalLibraryRequest())
    }
}
