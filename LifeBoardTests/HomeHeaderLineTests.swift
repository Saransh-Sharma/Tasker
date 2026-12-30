import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class HomeHeaderLineTests: XCTestCase {
    // Only planned work goes in this count. Someday has its own deadline row.
    func testLineJoinsDateCountAndTime() {
        let line = HomeHeaderLine(date: "Tue, Dec 29", taskCount: 6, planned: 190 * 60)
        XCTAssertEqual(line.text, "Tue, Dec 29 · 6 planned · 3h 10m")
    }

    func testAbsentPartsAreLeftOut() {
        XCTAssertEqual(HomeHeaderLine(date: "Tue, Dec 29").text, "Tue, Dec 29")
        XCTAssertEqual(HomeHeaderLine(date: "Tue, Dec 29").facts, [])
        XCTAssertNil(HomeHeaderLine(date: "Tue, Dec 29").overrunText)
        XCTAssertEqual(HomeHeaderLine(date: "Tue, Dec 29", taskCount: 1).text, "Tue, Dec 29 · 1 planned")
        XCTAssertEqual(HomeHeaderLine(date: "Tue, Dec 29", taskCount: 2, planned: 45 * 60).text, "Tue, Dec 29 · 2 planned · 45m")
        XCTAssertEqual(HomeHeaderLine(date: "Tue, Dec 29", taskCount: 2, planned: 120 * 60).facts, ["2 planned · 2h", "2 planned"])
    }

    func testTimeIsDroppedBeforeTheCount() {
        let line = HomeHeaderLine(date: "Wed, Dec 30", taskCount: 12, planned: 700 * 60)
        XCTAssertEqual(line.text, "Wed, Dec 30 · 12 planned · 11h 40m", "The longest usual day still fits whole")
        XCTAssertEqual(line.text(limit: 31), "Wed, Dec 30 · 12 planned")
        XCTAssertEqual(line.text(limit: 21), "Wed, Dec 30")
        XCTAssertEqual(line.text(limit: 1), "Wed, Dec 30", "The date is never dropped")
    }

    func testTaskCardDayNamesTheYearOnlyWhenItDiffers() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 29))!
        let next = calendar.date(from: DateComponents(year: 2027, month: 1, day: 2))!
        XCTAssertEqual(HomeTaskAgendaDatePicker.title(for: now, now: now, calendar: calendar), "Dec 29")
        XCTAssertEqual(HomeTaskAgendaDatePicker.title(for: next, now: now, calendar: calendar), "Jan 2, 2027")
    }

    func testYesterdaysNumbersNeverSitBesideTodaysDate() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let stale = HomeDayFacts(day: now.addingTimeInterval(-86_400), openTaskCount: 9, plannedDuration: 3_600)
        XCTAssertEqual(HomeHeaderLine(date: "Tue, Dec 29", facts: stale, now: now).text, "Tue, Dec 29")
    }
}
