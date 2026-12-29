import XCTest
@testable import LifeBoard

final class JournalPromptTests: XCTestCase {
    /// Stored with entries since the library shipped.
    private let shipped: Set<String> = [
        "gratitude.small", "gratitude.person", "gratitude.body",
        "morning.one", "morning.energy", "morning.worry",
        "evening.kept", "evening.letgo", "evening.tomorrow",
        "reframe.thought", "reframe.evidence", "reframe.next",
        "weekly.proud", "weekly.friction", "weekly.carry",
    ]

    func testIDsStayStable() {
        let ids = JournalPromptLibrary.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertTrue(shipped.isSuperset(of: ids), "Reuse a shipped id; never rename one")
        XCTAssertEqual(
            Set(JournalPromptLibrary.sets.map(\.id)), ["gratitude", "morning", "evening", "reframe", "weekly"]
        )
        XCTAssertEqual(JournalPrompt.contextual(daypart: .morning, hasEntry: false).id, "morning")
        XCTAssertEqual(JournalPrompt.contextual(daypart: .afternoon, hasEntry: false).id, "afternoon")
        XCTAssertEqual(JournalPrompt.contextual(daypart: .evening, hasEntry: false).id, "evening")
        XCTAssertEqual(JournalPrompt.contextual(daypart: .night, hasEntry: false).id, "night")
        XCTAssertEqual(JournalPrompt.contextual(daypart: .morning, hasEntry: true).id, "continue")
    }

    func testTheSevenPrompts() {
        XCTAssertEqual(Set(JournalPromptLibrary.all.map(\.title)), [
            "What has to happen today?",
            "What took longer than it should have?",
            "Who did you talk to?",
            "What did you put off?",
            "Best ten minutes of the day?",
            "What do you want to remember about today?",
            "What’s one thing for tomorrow?",
        ])
    }

    func testTheDailyPromptsComeFromTheSameSeven() {
        let titles = Set(JournalPromptLibrary.all.map(\.title))
        for daypart in [ResolvedDaypart.morning, .afternoon, .evening, .night] {
            XCTAssertTrue(titles.contains(JournalPrompt.contextual(daypart: daypart, hasEntry: false).title))
        }
    }
}
