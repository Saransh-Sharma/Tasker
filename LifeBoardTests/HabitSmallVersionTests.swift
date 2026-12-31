import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class HabitSmallVersionTests: XCTestCase {
    private let config = HabitTargetConfig(
        target: .quantitative(value: 30, unit: "min"), minimumTarget: .quantitative(value: 5, unit: "min")
    )

    func testTheDayCountsFromTheSmallVersion() {
        let counting = HabitAmountRule.countingAmount(for: config)
        XCTAssertEqual(counting, 5)
        XCTAssertTrue(HabitAmountRule.transition(before: 0, after: 5, target: counting ?? 0, isCompleted: false).resolve)
        XCTAssertFalse(HabitAmountRule.transition(before: 5, after: 20, target: counting ?? 0, isCompleted: true).unresolve)
        XCTAssertTrue(HabitAmountRule.transition(before: 5, after: 4, target: counting ?? 0, isCompleted: true).unresolve)
    }

    func testWithoutASmallVersionTheWholeTargetCounts() {
        XCTAssertEqual(HabitAmountRule.countingAmount(for: HabitTargetConfig(target: .timed(seconds: 600))), 600)
        XCTAssertNil(HabitAmountRule.countingAmount(for: HabitTargetConfig(target: .binary)))
        XCTAssertNil(HabitAmountRule.countingAmount(for: nil))
    }

    func testASmallVersionNeverExceedsTheTarget() {
        let odd = HabitTargetConfig(target: .timed(seconds: 60), minimumTarget: .timed(seconds: 600))
        XCTAssertEqual(HabitAmountRule.countingAmount(for: odd), 60)
    }

    func testTheCardSaysTheSmallVersionCounts() {
        func status(_ value: Double, done: Bool) -> String {
            HomeHabitCopy.status(
                kind: .buildAmount, isDoneToday: done, slippedToday: false, cleanDays: 0,
                amount: .init(value: value, target: 30, unit: "min", isTimed: false)
            )
        }
        XCTAssertTrue(status(5, done: true).hasSuffix("· counts"))
        XCTAssertTrue(status(30, done: true).hasSuffix("· done"))
        XCTAssertFalse(status(4, done: false).contains("·"))
    }
}
