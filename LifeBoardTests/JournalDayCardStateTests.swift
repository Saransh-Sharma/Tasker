import XCTest
@testable import LifeBoard

final class JournalDayCardStateTests: XCTestCase {
    private let dayID = UUID()
    private let facts = JournalDayFacts(
        tasksDone: ["Send the lease", "Call mom"], habitsDone: ["Read"], focusMinutes: 50
    )

    func testFactsStayAfterTheFirstEntry() {
        let empty = JournalDayCardState(facts: facts, blocks: [])
        let written = JournalDayCardState(facts: facts, blocks: [entry("The lease is done.")])

        XCTAssertFalse(empty.hasEntry)
        XCTAssertTrue(written.hasEntry)
        XCTAssertEqual(empty.factsDisplay, .open(facts.items))
        XCTAssertEqual(written.factsDisplay, .open(facts.items))
        XCTAssertEqual(facts.items.map(\.kind), [.tasks, .habits, .focus])
        XCTAssertEqual(facts.items.prefix(2).map(\.count), ["2 tasks", "1 habit"])
    }

    func testFactsFoldAfterClose() {
        // A close with no note and no energy leaves no entry behind.
        var state = JournalDayCardState(facts: facts, blocks: [], isClosed: true)

        XCTAssertEqual(state.factsDisplay, .folded(facts.items.map(\.count).joined(separator: " · ")))
        XCTAssertFalse(state.add(facts.items[0]), "A closed day takes no more facts")
        XCTAssertEqual(state.text, "")
    }

    func testAFactIsAddedOnce() {
        var state = JournalDayCardState(facts: facts, blocks: [], text: "A long day.\n")

        XCTAssertTrue(state.add(facts.items[0]))
        XCTAssertEqual(state.text, "A long day.\nFinished Send the lease, Call mom. ")
        XCTAssertFalse(state.add(facts.items[0]))
        XCTAssertEqual(state.text, "A long day.\nFinished Send the lease, Call mom. ")
        XCTAssertEqual(state.usedFacts, [.tasks])

        XCTAssertTrue(state.add(facts.items[1]))
        XCTAssertEqual(state.text, "A long day.\nFinished Send the lease, Call mom.\nKept up Read. ")
    }

    func testTheTraceGoesWithTheWords() {
        let saved = JournalDayCardState(facts: facts, blocks: [entry("Finished it.")], usedFacts: [.tasks])
        XCTAssertEqual(saved.usedFacts, [.tasks], "Saving clears the line, not the trace")
        XCTAssertEqual(JournalDayCardState(facts: facts, blocks: [], text: " ", usedFacts: [.tasks]).usedFacts, [])
    }

    func testNoFactsShowNothing() {
        XCTAssertEqual(JournalDayCardState(facts: JournalDayFacts(), blocks: []).factsDisplay, .hidden)
    }

    func testAMoodAloneLeavesThePageUnwritten() {
        let mood = JournalBlockValue(dayID: dayID, kind: .mood, mood: .calm)
        let state = JournalDayCardState(facts: facts, blocks: [mood])
        XCTAssertFalse(state.hasEntry)
        XCTAssertEqual(state.latestMoodBlock?.id, mood.id)
        XCTAssertTrue(state.rows(isEditing: false).isEmpty, "The date line already names it")
        XCTAssertEqual(state.rows(isEditing: true).map(\.id), [mood.id])
    }

    func testAMoodWithAReasonKeepsItsRow() {
        let mood = JournalBlockValue(dayID: dayID, kind: .mood, text: "reasons:work", mood: .calm)
        XCTAssertEqual(JournalDayCardState(facts: facts, blocks: [mood]).rows(isEditing: false).count, 1)
    }

    func testUsedFactsLastOneDay() throws {
        let suite = "JournalDayCardStateTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = JournalUsedFacts(defaults: defaults)
        let today = Date(timeIntervalSince1970: 1_798_500_000)

        store.save([.tasks, .focus], day: today)
        XCTAssertEqual(store.load(day: today), [.tasks, .focus])
        XCTAssertEqual(store.load(day: today.addingTimeInterval(86_400)), [])
    }

    private func entry(_ text: String) -> JournalBlockValue {
        JournalBlockValue(dayID: dayID, kind: .text, text: text)
    }
}
