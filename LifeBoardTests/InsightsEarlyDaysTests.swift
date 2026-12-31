import XCTest
@testable import LifeBoard

final class InsightsEarlyDaysTests: XCTestCase {
    private typealias Support = InsightsTestSupport

    private func window(daysAgo: [Int]) throws -> InsightWindow {
        try XCTUnwrap(InsightWindow.make(
            events: daysAgo.map { Support.event("habit", daysAgo: $0) },
            now: Support.now,
            calendar: Support.calendar
        ))
    }

    func testDaySixOfFourteen() throws {
        let window = try window(daysAgo: [0, 2, 3, 5])
        XCTAssertEqual(window.stage, .early(day: 6))
        XCTAssertEqual(window.claim, "Day 6 of 14 · Habits on 4 of 6 days")
        XCTAssertTrue(window.comparisonDays.isEmpty)
    }

    func testTheFirstClaimComesOnDayFourteen() throws {
        XCTAssertEqual(try window(daysAgo: [0]).claim, "Day 1 of 14 · Habits on 1 of 1 day")
        XCTAssertEqual(try window(daysAgo: [0, 12]).stage, .early(day: 13))
        XCTAssertEqual(try window(daysAgo: [0, 13]).stage, .claim)
    }
}
