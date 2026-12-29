import SwiftUI
import XCTest
@testable import LifeBoard

final class HabitBoardLayoutTests: XCTestCase {
    /// Card widths on a zoomed, small, regular and large phone.
    func testBoardFitsPhoneWidths() {
        for width in [288, 343, 361, 398] as [CGFloat] {
            for size in [DynamicTypeSize.large, .accessibility1] {
                let metrics = HabitBoardLayoutMetrics.forContainerWidth(width, dynamicTypeSize: size)
                let used = metrics.pinnedRailWidth + metrics.gridViewportWidth + 2 * metrics.boardPadding
                XCTAssertLessThanOrEqual(used, width, "\(width) points at \(size)")
                XCTAssertGreaterThanOrEqual(metrics.dayColumnWidth, 28)
                XCTAssertEqual(metrics.visibleColumns, 7)
            }
        }
    }

    func testRangeTitleDropsTheYearThisYear() {
        XCTAssertEqual(title(day(2026, 12, 23), day(2026, 12, 29), now: day(2026, 12, 29)), "Dec 23 – 29")
        XCTAssertEqual(title(day(2026, 3, 29), day(2026, 4, 4), now: day(2026, 12, 29)), "Mar 29 – Apr 4")
        XCTAssertEqual(title(day(2026, 12, 29), day(2027, 1, 4), now: day(2027, 1, 4)), "Dec 29 – Jan 4")
    }

    func testRangeTitleNamesAnotherYearOnce() {
        XCTAssertEqual(title(day(2025, 12, 23), day(2025, 12, 29), now: day(2026, 1, 5)), "Dec 23 – 29, 2025")
        XCTAssertEqual(title(day(2025, 3, 29), day(2025, 4, 4), now: day(2026, 1, 5)), "Mar 29 – Apr 4, 2025")
    }

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    private func title(_ start: Date, _ end: Date, now: Date) -> String {
        HabitBoardRangeTitle.text(from: start, to: end, now: now, calendar: calendar, locale: Locale(identifier: "en_US"))
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
}
