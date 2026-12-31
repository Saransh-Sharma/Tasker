import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class EvaEmptyStateFactsTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }

    private func event(_ title: String, _ start: Date, isAllDay: Bool = false) -> TaskerCalendarEventSnapshot {
        TaskerCalendarEventSnapshot(
            id: title, calendarID: "work", calendarTitle: "Work", title: title,
            startDate: start, endDate: start.addingTimeInterval(3_600), isAllDay: isAllDay
        )
    }

    private func facts(
        _ tasks: [TaskDefinition], _ events: [TaskerCalendarEventSnapshot]
    ) -> EvaEmptyStateFacts {
        .make(tasks: tasks, events: events, now: date(10, 9), calendar: calendar)
    }

    func testLineAndThreeChips() {
        let time = EvaEmptyStateFacts.clock(date(10, 14), calendar: calendar)
        let result = facts([
            TaskDefinition(title: "Call mom", dueDate: date(10, 17), scheduledStartAt: date(10, 16)),
            TaskDefinition(title: "Send the lease", dueDate: date(10, 12), scheduledStartAt: date(10, 11)),
            TaskDefinition(title: "Water plants", dueDate: date(10, 0)),
            TaskDefinition(title: "Old one", dueDate: date(8, 0)),
            TaskDefinition(title: "Older one", dueDate: date(7, 0)),
            TaskDefinition(title: "Next day", dueDate: date(11, 0)),
            TaskDefinition(title: "Finished", dueDate: date(10, 0), isComplete: true)
        ], [
            event("Past", date(10, 8)),
            event("Holiday", date(10, 13), isAllDay: true),
            event("Later", date(10, 15)),
            event("Next", date(10, 14)),
            event("Another day", date(11, 10))
        ])

        XCTAssertEqual(result.line, "3 tasks left · next event \(time)")
        XCTAssertEqual(result.chips.map(\.prompt.title), [
            "Plan around the \(time) event",
            "Start with “Send the lease”",
            "Move 2 tasks from earlier"
        ])
    }

    /// A chip asks; it must never read as an order to add or change a record.
    func testChipsReachTheRightRoute() {
        let result = facts([
            TaskDefinition(title: "Send the lease", dueDate: date(10, 0)),
            TaskDefinition(title: "Old one", dueDate: date(8, 0))
        ], [event("Next", date(10, 14))])
        XCTAssertEqual(
            result.chips.map { EvaTurnRouter.route(for: $0.prompt.submissionText) },
            [.dayPlanning, .chatAnswer, .taskMutation]
        )
        XCTAssertNil(result.chips[0].prompt.submissionText.rangeOfCharacter(from: .decimalDigits))

        let order = facts([TaskDefinition(title: "Move boxes at 3 PM", dueDate: date(10, 0))], [])
        XCTAssertEqual(order.chips[0].prompt.title, "Start with “Move boxes at 3 PM”")
        XCTAssertEqual(order.chips[0].prompt.submissionText, "What should I focus on first today?")
    }

    func testNothingToSayShowsNothing() {
        XCTAssertEqual(facts([], []), .empty)
        XCTAssertNil(EvaEmptyStateFacts.empty.line)
        XCTAssertTrue(EvaEmptyStateFacts.empty.openers(filledWith: []).isEmpty)
    }

    func testOneFactAloneOpensTheLine() {
        let time = EvaEmptyStateFacts.clock(date(10, 14), calendar: calendar)
        XCTAssertEqual(facts([], [event("Next", date(10, 14))]).line, "Next event \(time)")
        XCTAssertEqual(facts([TaskDefinition(title: "One", dueDate: date(10, 0))], []).line, "1 task left")
    }

    func testStagedOpenersFillOnlyTheFreePlaces() {
        let result = facts([TaskDefinition(title: "One", dueDate: date(10, 0))], [])
        let chips = result.openers(filledWith: EvaStarterPrompt.activationDefaults)
        XCTAssertEqual(chips.count, EvaEmptyStateFacts.maxChips)
        XCTAssertEqual(chips.first?.prompt.title, "Start with “One”")
    }
}
