import XCTest
@testable import LifeBoard

final class InsightsWhyTests: XCTestCase {
    private typealias Support = InsightsTestSupport

    func testWhyListsExactlyTheCountedDays() throws {
        let window = try XCTUnwrap(InsightWindow.make(
            events: Support.twoWeeks(), now: Support.now, calendar: Support.calendar
        ))
        let rows = window.whyRows(now: Support.now, calendar: Support.calendar, locale: Support.locale)

        XCTAssertEqual(rows.map(\.title), ["Dec 23 – 29", "Dec 16 – 22"])
        XCTAssertEqual(rows.map(\.marks.count), [7, 7])
        let counted = rows.flatMap(\.marks).filter(\.isCounted).map(\.day)
        XCTAssertEqual(Set(counted), Set([0, 1, 2, 4, 5, 6, 7, 9, 13].map(Support.day)))
        XCTAssertEqual(rows[0].marks.filter(\.isCounted).count, window.count)
        XCTAssertEqual(rows[1].marks.filter(\.isCounted).count, window.comparisonCount)
        XCTAssertEqual(window.basis, "Based on 14 days · 9 with habits")
    }
}
