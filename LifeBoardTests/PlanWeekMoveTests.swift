import XCTest
@testable import LifeBoard

final class PlanWeekMoveTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "UTC")!
        value.locale = Locale(identifier: "en_US")
        return value
    }

    private func day(_ value: Int, month: Int = 7, zone: String = "UTC") -> PlanningDay {
        PlanningDay(year: 2026, month: month, day: value, timeZoneIdentifier: zone)
    }

    private var week: [PlanningDay] { (12...18).map { day($0) } }

    private func summary(_ day: PlanningDay) -> PlanWeekDaySummary {
        PlanWeekDaySummary(
            day: day,
            capacity: CapacityBudget(
                workingDuration: 0, fixedCalendarDuration: 0, internalFixedDuration: 0,
                bufferDuration: 0, plannedEstimatedDuration: 0, missingEstimateCount: 0
            ),
            mustDoCount: 0,
            deadlineCount: 0
        )
    }

    func testTheWeekStartsAtToday() {
        let days = PlanWeekLayout.split(week.map(summary), today: day(14))
        XCTAssertEqual(days.earlier.map(\.day), [day(12), day(13)])
        XCTAssertEqual(days.shown.first?.day, day(14))
        XCTAssertTrue(PlanWeekLayout.split(week.map(summary), today: day(30)).earlier.isEmpty, "Another week shows whole")
    }

    func testRangeNamesBothEnds() throws {
        let days = [day(27, month: 12), PlanningDay(year: 2027, month: 1, day: 2, timeZoneIdentifier: "UTC")]
        let title = try XCTUnwrap(PlanWeekLayout.rangeTitle(days, calendar: calendar))
        XCTAssertTrue(title.contains("Dec 27"), title)
        XCTAssertTrue(title.contains("Jan 2"), title)
        XCTAssertNil(PlanWeekLayout.rangeTitle([], calendar: calendar))
    }

    func testTimedWorkComesFirstAndADayOnlyDateIsNoTime() {
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 7, day: 14))!
        func task(_ title: String, start: Date?, due: Date? = nil) -> PlanningTaskSummary {
            let id = UUID()
            return PlanningTaskSummary(id: id, title: title, dueDate: due, metadata: .init(taskID: id), scheduledStartAt: start)
        }
        let tasks = [
            task("Day only", start: midnight, due: midnight),
            task("At three", start: midnight.addingTimeInterval(15 * 3_600)),
            task("At one", start: midnight.addingTimeInterval(13 * 3_600)),
            task("Left over", start: midnight.addingTimeInterval(-20 * 3_600))
        ]
        XCTAssertEqual(
            PlanWeekLayout.ordered(tasks, on: day(14), calendar: calendar).map(\.title),
            ["At one", "At three", "Day only", "Left over"]
        )
    }
}
