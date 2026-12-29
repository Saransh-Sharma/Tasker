import XCTest
@testable import LifeBoard

/// Month names over the graph stay on one line, or are left out.
final class HabitGraphMonthsTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    func testAMonthIsNamedWhereItBegins() {
        // Eleven weeks from Monday 6 July 2026.
        let labels = HabitGraphMonths.labels(for: weeks(from: 6, count: 11), spanning: 2, calendar: calendar)
        XCTAssertEqual(labels, ["Jul", "", "", "", "Aug", "", "", "", "", "Sep", ""])
    }

    func testANameWithNoRoomIsLeftOut() {
        // One week of July is left before August, and September has one week.
        let labels = HabitGraphMonths.labels(for: weeks(from: 27, count: 7), spanning: 3, calendar: calendar)
        XCTAssertEqual(labels, ["", "Aug", "", "", "", "", ""])
    }

    func testAWeekWithoutDaysHasNoName() {
        XCTAssertEqual(HabitGraphMonths.labels(for: [nil, nil], spanning: 1, calendar: calendar), ["", ""])
        XCTAssertEqual(HabitGraphMonths.labels(for: [], spanning: 1, calendar: calendar), [])
    }

    private func weeks(from day: Int, count: Int) -> [Date?] {
        let first = calendar.date(from: DateComponents(year: 2026, month: 7, day: day))!
        return (0..<count).map { calendar.date(byAdding: .day, value: 7 * $0, to: first) }
    }
}
