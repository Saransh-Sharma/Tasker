import XCTest
@testable import LifeBoard

/// Each mark under "Why?" says which weekday it is.
@MainActor
final class InsightsWhyDayTests: XCTestCase {
    func testAMarkCarriesItsWeekdayInitial() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        // A Monday to Sunday week, whatever day the week starts on.
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 28)))
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
        for firstWeekday in [1, 2, 7] {
            calendar.firstWeekday = firstWeekday
            XCTAssertEqual(
                days.map { InsightsWhyRows.weekdayInitial($0, calendar: calendar) },
                ["M", "T", "W", "T", "F", "S", "S"]
            )
        }
    }
}
