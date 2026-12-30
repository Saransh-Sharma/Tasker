import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// The morning notification's one line: how many, how long, when it starts.
final class MorningBriefLineTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 29) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func task(_ title: String, due: Date, minutes: Double? = nil, start: Date? = nil) -> PlanningTaskSummary {
        let id = UUID()
        return PlanningTaskSummary(
            id: id, title: title, dueDate: due, estimatedDuration: minutes.map { $0 * 60 },
            metadata: PlanningTaskMetadata(taskID: id), scheduledStartAt: start
        )
    }

    private func event(_ title: String, at start: Date, allDay: Bool = false, participation: CalendarParticipation? = nil) -> CalendarCommitment {
        CalendarCommitment(
            id: title, calendarID: "work", title: title, startAt: start,
            endAt: start.addingTimeInterval(1_800), isAllDay: allDay, participation: participation
        )
    }

    /// With the formatter's narrow space made plain.
    private func plain(_ text: String?) -> String? {
        text?.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    func testCountPlannedAndFirstEvent() {
        let plan = MorningPlan(
            openTasks: [
                task("Write proposal", due: at(18), minutes: 180, start: at(11)),
                task("Call bank", due: at(18), minutes: 80),
                task("Pack", due: at(18), minutes: 60),
                task("Water plants", due: at(18)),
                task("Book flight", due: at(18, day: 30), minutes: 45)
            ],
            eventStarts: [at(9)],
            calendar: calendar
        )
        XCTAssertEqual(plain(plan.body(on: at(0), readAt: at(8))), "4 planned · 5h 20m · first at 9:00 AM")
        XCTAssertEqual(plain(plan.body(on: at(0, day: 30), readAt: at(8, day: 30))), "1 planned · 45m")
    }

    func testFirstIsTheFirstStillAhead() {
        let plan = MorningPlan(
            openTasks: [task("Write proposal", due: at(18), start: at(11))],
            eventStarts: [at(7), at(9, day: 30)],
            calendar: calendar
        )
        XCTAssertEqual(plain(plan.body(on: at(0), readAt: at(8))), "1 planned · first at 11:00 AM")
    }

    func testZeroPartsAreOmitted() {
        func line(_ count: Int, _ estimate: TimeInterval, _ first: Date?) -> String? {
            plain(MorningBriefLine.text(plannedCount: count, estimate: estimate, firstAt: first, calendar: calendar))
        }
        XCTAssertEqual(line(4, 0, nil), "4 planned")
        XCTAssertEqual(line(4, 7_200, nil), "4 planned · 2h")
        XCTAssertEqual(line(0, 0, at(9)), "First at 9:00 AM")
        XCTAssertNil(line(0, 0, nil))
        // A start at midnight is a day, not a time.
        let dayOnly = MorningPlan(openTasks: [task("Pack", due: at(0), start: at(0))], eventStarts: [], calendar: calendar)
        XCTAssertEqual(dayOnly.body(on: at(0), readAt: at(0)), "1 planned")
    }

    func testNoTitleAppears() {
        let events = MorningPlanReader.starts(of: [event("Therapy", at: at(9))])
        let plan = MorningPlan(
            openTasks: [task("Refill prescription", due: at(18), minutes: 30)], eventStarts: events, calendar: calendar
        )
        let body = plan.body(on: at(0), readAt: at(8)) ?? ""
        XCTAssertFalse(body.isEmpty)
        XCTAssertFalse(body.contains("Refill"))
        XCTAssertFalse(body.contains("Therapy"))
        XCTAssertLessThanOrEqual(body.split(separator: " ").count, 12)
    }

    func testOnlyEventsThePersonIsGoingToCount() {
        let starts = MorningPlanReader.starts(of: [
            event("Holiday", at: at(0), allDay: true),
            event("Declined", at: at(8), participation: .declined),
            event("Standup", at: at(9), participation: .accepted)
        ])
        XCTAssertEqual(starts, [at(9)])
    }

    /// No count beats a wrong one.
    func testAnUnreadPlanHasNoNumbers() async {
        struct Unreadable: Error {}
        let reader = MorningPlanReader(openTasks: { throw Unreadable() }, commitments: nil, calendar: calendar)
        let morning = at(8)
        let plan = await withCheckedContinuation { continuation in
            reader.read([], now: morning) { continuation.resume(returning: $0) }
        }
        let body = plan.body(on: at(0), readAt: morning)
        XCTAssertNotNil(body)
        XCTAssertNil(body?.rangeOfCharacter(from: .decimalDigits))
    }
}
