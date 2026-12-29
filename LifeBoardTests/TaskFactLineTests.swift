import XCTest
@testable import LifeBoard

final class TaskFactLineTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    /// Tuesday, 9:00 AM.
    private var now: Date { date(24, 9) }

    func testDurationThenDue() {
        XCTAssertEqual(fact(due: date(24, 15), duration: 25 * 60), "25 min · due 3:00 PM")
        XCTAssertEqual(fact(planned: date(24), due: date(27), duration: 25 * 60), "25 min · due Fri")
        XCTAssertEqual(fact(planned: date(24), due: date(25)), "due tomorrow")
    }

    func testTimeTodayThenDuration() {
        XCTAssertEqual(fact(start: date(24, 14), duration: 25 * 60), "2:00 PM · 25 min")
        XCTAssertEqual(
            fact(start: date(24, 14), planned: date(24), due: date(27), duration: 25 * 60),
            "2:00 PM · 25 min",
            "Never more than two facts"
        )
    }

    func testAnotherDayIsNamed() {
        XCTAssertEqual(fact(planned: date(25), duration: 25 * 60), "Tomorrow · 25 min")
        XCTAssertEqual(fact(start: date(27, 14)), "Fri")
        XCTAssertEqual(fact(planned: date(24 + 10)), "Mar 6")
    }

    func testDeadlineEqualToThePlanIsNotRepeated() {
        XCTAssertEqual(fact(start: date(24, 14), due: date(24, 14)), "2:00 PM")
        XCTAssertEqual(fact(planned: date(25), due: date(25)), "Tomorrow")
        XCTAssertEqual(fact(start: date(24, 14), due: date(24, 17)), "2:00 PM · due 5:00 PM")
    }

    func testAgeOnlyWithoutTimeOrDeadline() {
        XCTAssertEqual(fact(planned: date(22)), "2 days old")
        XCTAssertEqual(fact(due: date(22, 15), duration: 25 * 60), "25 min · 2 days old")
        XCTAssertEqual(fact(start: date(24, 14), planned: date(22)), "2:00 PM")
        XCTAssertEqual(fact(planned: date(22), due: date(24, 15)), "due 3:00 PM")
    }

    func testNothingTrueIsNil() {
        XCTAssertNil(fact())
        XCTAssertNil(fact(planned: date(24)))
        XCTAssertNil(fact(planned: date(24), due: date(24), duration: 0))
    }

    private func fact(
        start: Date? = nil, planned: Date? = nil, due: Date? = nil, duration: TimeInterval? = nil
    ) -> String? {
        RowFact.text(start: start, planned: planned, due: due, duration: duration, now: now, calendar: calendar)?
            // iOS writes a narrow space before AM and PM.
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    private func date(_ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 2, day: day, hour: hour))!
    }
}
