import LifeBoardDomain
import LifeBoardUI
import XCTest
@testable import LifeBoard

final class MoveOptionsTests: XCTestCase {
    private let calendar = DayCloseTestSupport.calendar
    private let now = DayCloseTestSupport.time(hour: 10, minute: 7)

    func testOrderIsFixed() {
        let options = available([task()], windows: [window(from: 14, to: 16)])
        XCTAssertEqual(
            options.rows.map(\.kind),
            [.today, .laterToday, .tomorrow, .pickDay, .someday, .letGo, .alreadyDone]
        )
        XCTAssertEqual(options.rows.map(\.kind.title), DecisionDestination.allCases.map(\.title))
    }

    func testLaterTodayNeedsAFittingWindow() {
        let hour = task(estimate: 60 * 60)
        XCTAssertNil(later(available([hour], windows: [])))
        XCTAssertNil(later(available([hour], windows: [window(from: 8, to: 10)])), "already over")
        // 10:15 to 11:00 is what is left of it.
        XCTAssertNil(later(available([hour], windows: [window(from: 9, to: 11)])))
        XCTAssertEqual(
            later(available([hour], windows: [window(from: 9, to: 11), window(from: 16, to: 18)])),
            DayCloseTestSupport.time(hour: 16)
        )
    }

    func testLaterTodayHoldsEverySelectedTask() {
        let pair = [task(estimate: 45 * 60), task(estimate: 45 * 60)]
        XCTAssertNil(later(available(pair, windows: [window(from: 14, to: 15)])))
        XCTAssertNotNil(later(available(pair, windows: [window(from: 14, to: 16)])))
    }

    func testTodayHiddenWhenAlreadyToday() {
        let planned = task(day: DayCloseTestSupport.day)
        XCTAssertFalse(available([planned]).rows.contains { $0.kind == .today })
        // One of the two still has somewhere to go.
        XCTAssertTrue(available([planned, task(day: DayCloseTestSupport.yesterday)]).rows.contains { $0.kind == .today })
    }

    func testSomedayHiddenWhenAlreadyThere() {
        XCTAssertFalse(available([task(disposition: .someday)]).rows.contains { $0.kind == .someday })
    }

    func testAFinishedTaskHasNoRows() {
        XCTAssertTrue(available([task(isComplete: true)]).rows.isEmpty)
    }

    func testMoreListsOnlyWhatWouldChangeTheTask() {
        XCTAssertEqual(available([task(day: DayCloseTestSupport.day)]).more, [.unschedule, .keepAsIs, .waiting, .paused, .delete])
        XCTAssertEqual(available([task(availability: .waiting)]).more, [.keepAsIs, .paused, .delete])
    }

    /// On no day, but a deadline of today keeps it on today's lists.
    func testUnscheduleIsOfferedForAnArrivedDeadline() {
        var due = task()
        due.state.dueDate = now
        XCTAssertTrue(available([due]).more.contains(.unschedule))
        due.state.dueDate = calendar.date(byAdding: .day, value: 2, to: now)
        XCTAssertFalse(available([due]).more.contains(.unschedule))
    }

    private func available(_ tasks: [MovableTask], windows: [FreeWindow] = []) -> MoveOptions {
        MoveOptions.available(for: tasks, now: now, freeWindows: windows, calendar: calendar)
    }

    private func later(_ options: MoveOptions) -> Date? {
        options.rows.first { $0.kind == .laterToday }?.time
    }

    private func window(from start: Int, to end: Int) -> FreeWindow {
        FreeWindow(startAt: DayCloseTestSupport.time(hour: start), endAt: DayCloseTestSupport.time(hour: end))
    }

    private func task(
        day: PlanningDay? = nil,
        disposition: UnscheduledDisposition = .inbox,
        availability: TaskAvailability = .actionable,
        estimate: TimeInterval? = nil,
        isComplete: Bool = false
    ) -> MovableTask {
        MovableTask(
            planning: PlanningTaskMetadata(
                taskID: UUID(), planningDay: day, availability: availability, unscheduledDisposition: disposition
            ),
            estimatedDuration: estimate,
            isComplete: isComplete
        )
    }
}
