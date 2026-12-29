import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class HomeTaskRowFactTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()
    private var now: Date { at(29, 9) }

    func testTimeThenDurationThenAge() {
        XCTAssertEqual(fact(start: at(29, 14), minutes: 25), "2:00 PM · 25 min")
        XCTAssertEqual(fact(start: at(29, 14)), "2:00 PM")
        XCTAssertEqual(fact(due: at(29), minutes: 25), "25 min", "A day with no time shows no clock")
        XCTAssertEqual(fact(due: at(27), minutes: 25), "25 min · 2 days old")
        XCTAssertNil(fact(due: at(29)))
    }

    private func fact(start: Date? = nil, due: Date? = nil, minutes: Double? = nil) -> String? {
        let id = UUID()
        let task = PlanningTaskSummary(
            id: id, title: "Draft update", dueDate: due, estimatedDuration: minutes.map { $0 * 60 },
            metadata: .init(taskID: id), scheduledStartAt: start
        )
        // iOS writes a narrow space before AM and PM.
        return RowFact.text(for: task, now: now, calendar: calendar)?.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    private func at(_ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }
}
