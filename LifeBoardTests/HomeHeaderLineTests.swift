import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class HomeHeaderLineTests: XCTestCase {
    func testLineJoinsDateCountAndTime() {
        let line = HomeHeaderLine(date: "Tue, Dec 29", taskCount: 6, planned: 190 * 60)
        XCTAssertEqual(line.text, "Tue, Dec 29 · 6 tasks · 3h 10m")
    }

    func testAbsentPartsAreLeftOut() {
        XCTAssertEqual(HomeHeaderLine(date: "Tue, Dec 29").text, "Tue, Dec 29")
        XCTAssertNil(HomeHeaderLine(date: "Tue, Dec 29").facts)
        XCTAssertEqual(HomeHeaderLine(date: "Tue, Dec 29", taskCount: 1).text, "Tue, Dec 29 · 1 task")
        XCTAssertEqual(HomeHeaderLine(date: "Tue, Dec 29", taskCount: 2, planned: 45 * 60).facts, "2 tasks · 45m")
        XCTAssertEqual(HomeHeaderLine(date: "Tue, Dec 29", taskCount: 2, planned: 120 * 60).facts, "2 tasks · 2h")
    }

    func testYesterdaysNumbersNeverSitBesideTodaysDate() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let stale = HomeDayFacts(day: now.addingTimeInterval(-86_400), openTaskCount: 9, plannedDuration: 3_600)
        XCTAssertEqual(HomeHeaderLine(date: "Tue, Dec 29", facts: stale, now: now).text, "Tue, Dec 29")
    }
}
