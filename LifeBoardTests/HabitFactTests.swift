import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// One fact per habit row, the most useful one.
final class HabitFactTests: XCTestCase {
    private let water = HomeHabitCopy.Amount(value: 3, target: 8, unit: "glasses", isTimed: false)
    private let week = HomeHabitCopy.PeriodProgress(text: "2 of 3 this week", isMet: false)

    func testCoveredYesterdayOutranksAmountLeft() {
        let reading = HabitStreakFixture.reading(count: 6, missed: [1])
        XCTAssertEqual(
            HabitFact.line(event: HabitEventGate.news(in: reading), reading: reading, amount: water, streak: 5),
            "Yesterday covered · 1 cover left"
        )
    }

    func testACoverFromBeforeTheWeekendNamesItsDay() {
        let reading = HabitStreakFixture.reading(count: 10, missed: [4], off: [1, 2, 3])
        XCTAssertEqual(
            HabitFact.line(event: HabitEventGate.news(in: reading), reading: reading, streak: 6),
            "Fri covered · 1 cover left"
        )
    }

    func testReconnectOfferOutranksAmountLeft() {
        let reading = HabitStreakFixture.reading(count: 15, missed: [1, 2, 3])
        XCTAssertEqual(HabitFact.line(reading: reading, amount: water, streak: 0), "2 days in a row reconnects 12")
        XCTAssertEqual(
            HabitFact.line(event: HabitEventGate.news(in: reading), reading: reading, amount: water, streak: 0),
            "New streak · 2 days in a row reconnects 12"
        )
    }

    func testAmountLeftOutranksWeeklyProgress() {
        XCTAssertEqual(HabitFact.line(amount: water, period: week, streak: 12), "3 of 8 glasses")
    }

    func testWeeklyProgressOutranksTheStreak() {
        XCTAssertEqual(HabitFact.line(period: week, streak: 12), "2 of 3 this week")
    }

    /// The amount used to leave the row the moment it was reached.
    func testAReachedAmountStaysBeforeTheStreak() {
        let done = HomeHabitCopy.Amount(value: 8, target: 8, unit: "glasses", isTimed: false)
        XCTAssertEqual(HabitFact.line(amount: done, streak: 12), "8 of 8 glasses · 12-day streak")
        XCTAssertEqual(HabitFact.line(amount: done, period: week, streak: 12), "8 of 8 glasses · 2 of 3 this week")
        XCTAssertEqual(HabitFact.line(amount: done, streak: 0), "8 of 8 glasses")
        XCTAssertEqual(HabitFact.line(streak: 12, isQuit: true), "Clean 12 days")
    }

    func testNothingToSayIsNil() {
        XCTAssertNil(HabitFact.line(streak: 0))
    }
}
