import XCTest
@testable import LifeBoard

/// A day that no longer fits is noticed from tasks and estimates alone.
final class SlippingDayTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// December 29, 2026.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 29) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private var hours: [DateInterval] { [DateInterval(start: at(9), end: at(18))] }

    private func task(_ minutes: Double?) -> PlanningTaskSummary {
        let id = UUID()
        return PlanningTaskSummary(
            id: id, title: "Write spec", estimatedDuration: minutes.map { $0 * 60 },
            metadata: PlanningTaskMetadata(taskID: id)
        )
    }

    private func evaluate(
        _ tasks: [PlanningTaskSummary],
        blocks: [InternalTimeBlock] = [],
        events: [PlanningFixedCommitment] = []
    ) -> SlippingDay.Verdict {
        SlippingDay.evaluate(
            tasks: tasks, blocks: blocks, events: events, workingHours: hours, now: at(16), calendar: calendar
        )
    }

    func testThirtyMinutesOverSurfaces() {
        // Two hours are left at 4 PM.
        XCTAssertEqual(evaluate([task(90), task(59)]), .fits)
        XCTAssertEqual(evaluate([task(90), task(60)]), .over(by: 30 * 60, finishTime: at(18, 30)))
    }

    func testNeedsNoTimeBlocks() {
        XCTAssertEqual(evaluate([task(200), task(nil)], blocks: []), .over(by: 80 * 60, finishTime: at(19, 20)))
    }

    func testEventsStillAheadTakeTime() {
        let events = [
            PlanningFixedCommitment(id: "standup", title: "Standup", startAt: at(10), endAt: at(11), source: .externalCalendar),
            PlanningFixedCommitment(id: "review", title: "Review", startAt: at(17), endAt: at(18), source: .externalCalendar)
        ]
        // An hour is left; the second hour of work waits for the review to end.
        XCTAssertEqual(evaluate([task(120)], events: events), .over(by: 60 * 60, finishTime: at(19)))
    }

    /// A block made for a task is that task, not time away from it.
    func testATasksOwnBlockIsNotCountedTwice() {
        let work = task(90)
        let block = InternalTimeBlock(title: "Write spec", startAt: at(16), endAt: at(17, 30), taskID: work.id, isFixed: true)
        let shown = PlanningFixedCommitment(
            id: block.id.uuidString, title: block.title, startAt: block.startAt, endAt: block.endAt, source: .internalBlock
        )
        XCTAssertEqual(evaluate([work], blocks: [block], events: [shown]), .fits)
    }

    @MainActor
    func testAtMostTwiceADay() throws {
        let suite = "SlippingDayTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let log = SlippingDayLog(defaults: defaults, calendar: calendar)

        log.note(isOver: true, now: at(12))
        log.note(isOver: true, now: at(13))
        XCTAssertTrue(log.allows(now: at(13)), "Drawing it again is still the first time")
        log.note(isOver: false, now: at(14))
        log.note(isOver: true, now: at(15))
        XCTAssertTrue(log.allows(now: at(15)))
        XCTAssertTrue(SlippingDayLog(defaults: defaults, calendar: calendar).allows(now: at(15)), "A relaunch is not a new time")
        log.note(isOver: false, now: at(16))
        log.note(isOver: true, now: at(17))
        XCTAssertFalse(log.allows(now: at(17)))
        XCTAssertTrue(log.allows(now: at(9, day: 30)), "A new day starts over")
    }

    /// Home's row and Plan's header say the same thing about the same day.
    func testHomeAndPlanUseOneDecision() {
        func facts(_ minutes: Double) -> HomeDayFacts {
            HomeDayFacts(day: at(0), openTaskCount: 1, plannedDuration: minutes * 60, workingIntervals: hours)
        }
        XCTAssertNil(SlippingDay.overrun(in: facts(149), now: at(16), calendar: calendar))
        XCTAssertEqual(SlippingDay.overrun(in: facts(150), now: at(16), calendar: calendar), 30 * 60)
        XCTAssertEqual(HomeHeaderLine(date: "", facts: facts(150), now: at(16), calendar: calendar).over, 30 * 60)
        XCTAssertNil(SlippingDay.overrun(in: nil, now: at(16), calendar: calendar))
    }
}
