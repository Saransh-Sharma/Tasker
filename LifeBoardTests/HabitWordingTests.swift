import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// A streak is called a streak, and the sheet says exactly what the rule does.
final class HabitWordingTests: XCTestCase {
    /// The history drawn in the plan: 30 days ending today.
    private let reading = HabitStreakFixture.reading(
        count: 29, missed: [26, 18, 17, 16, 15], small: [22], off: [12, 11]
    )

    func testSheetNamesTheStreakAndItsCovers() {
        XCTAssertEqual(HabitStreakLines.summary(HabitStreakFixture.reading(count: 22)), "22-day streak · 2 covers left")
        XCTAssertEqual(HabitStreakLines.summary(HabitStreakFixture.reading(count: 12, isQuit: true)), "Clean 12 days")
        XCTAssertEqual(HabitStreakLines.summary(HabitStreakFixture.reading(count: 15, missed: [1, 2, 3])), "No streak now · 0 covers left")
    }

    func testDetailLineWaitsForTheCovers() {
        XCTAssertEqual(HabitStreakLines.headline(streak: 12, best: 39, isQuit: false, run: nil), "12-day streak · best 39")
        let run = HabitStreakFixture.reading(count: 6, missed: [1]).run
        XCTAssertEqual(HabitStreakLines.headline(streak: 12, best: 39, isQuit: false, run: run), "12-day streak · best 39 · 1 cover left")
        XCTAssertEqual(HabitStreakLines.headline(streak: 0, best: 0, isQuit: false, run: nil), "No streak yet")
    }

    func testRowsReadAsSentences() {
        let rows = HabitStreakLines.markRows(reading)
        XCTAssertEqual(rows.map(\.label), ["Nov 30", "Dec 10", "Dec 20"])
        XCTAssertEqual(rows.map(\.marks.count), [10, 10, 10])
        XCTAssertEqual(rows.map(\.spoken), [
            "Nov 30 to Dec 9: 8 done, 1 small, 1 covered",
            "Dec 10 to 19: 4 done, 2 covered, 2 off, 2 not logged",
            "Dec 20 to 29: 9 done, today open",
        ])
    }

    func testEventsAreDated() {
        XCTAssertEqual(HabitStreakLines.eventLines(reading).map { "\($0.date) \($0.text)" }, [
            "Dec 13 Streak ended at 10",
            "Dec 16 Reconnected at 12",
        ])
    }

    func testOnlyHabitsWithCoversExplainCovers() {
        XCTAssertEqual(HabitStreakLines.rules(isQuit: false, goalPeriod: nil), [
            "Done and small days count. Days off are skipped.",
            "2 covers fill gaps. 7 days shown up earn one back.",
            "Back within 7 days, 2 in a row, reconnects a streak.",
        ])
        let others = HabitStreakLines.rules(isQuit: true, goalPeriod: nil) + HabitStreakLines.rules(isQuit: false, goalPeriod: .week)
        XCTAssertFalse(others.contains { $0.contains("cover") || $0.contains("reconnects") })
    }
}
