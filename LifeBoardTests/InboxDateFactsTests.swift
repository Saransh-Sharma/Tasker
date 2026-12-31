import XCTest
@testable import LifeBoard

/// The Inbox shows every date it will save.
final class InboxDateFactsTests: XCTestCase {
    private let calendar = Calendar.current
    /// 2026-06-17 10:00, a Wednesday.
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: 17, hour: 10))!
    }

    func testAPlanAndADeadlineBothShow() {
        XCTAssertEqual(facts("Draft report tomorrow by Friday").planned, "Tomorrow")
        XCTAssertEqual(facts("Draft report tomorrow by Friday").due, "Due Fri")
        XCTAssertEqual(facts("Draft report tomorrow by Friday").text, "Tomorrow · Due Fri")
    }

    func testATimeStaysWithThePlan() throws {
        let three = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 18, hour: 15)))
        let time = three.formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(facts("Draft report tomorrow 3pm by Friday").text, "Tomorrow \(time) · Due Fri")
    }

    func testOneDateShowsAlone() {
        XCTAssertEqual(facts("Draft report tomorrow").text, "Tomorrow")
        XCTAssertEqual(facts("Draft report by Friday").text, "Due Fri")
        XCTAssertNil(facts("Draft report").text)
    }

    func testASavedDayWithoutATimeShowsNoClock() throws {
        let today = calendar.startOfDay(for: now)
        func saved(_ planned: Date?, due: Date?, isAllDay: Bool = false) -> String? {
            InboxDateFacts(
                existing: InboxMergeDestinationSnapshot(title: "Milk", plannedDate: planned, dueDate: due, isAllDay: isAllDay),
                now: now, calendar: calendar
            ).text
        }
        XCTAssertEqual(saved(today, due: today), "Today", "Stored with only a due day")
        XCTAssertEqual(saved(today, due: nil), "Today")
        let friday = try XCTUnwrap(calendar.date(byAdding: .day, value: 2, to: today))
        XCTAssertEqual(saved(today, due: friday), "Today · Due Fri")
        let three = try XCTUnwrap(calendar.date(bySettingHour: 15, minute: 0, second: 0, of: now))
        XCTAssertEqual(saved(three, due: nil), "Today \(three.formatted(date: .omitted, time: .shortened))")
    }

    private func facts(_ text: String) -> InboxDateFacts {
        InboxDateFacts(TaskCaptureParser.parse(text, now: now, calendar: calendar), now: now, calendar: calendar)
    }
}
