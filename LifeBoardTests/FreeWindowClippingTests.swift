import XCTest
@testable import LifeBoard

/// Nothing may be scheduled in the past: every action that places work in free
/// time uses what is left of the window, not the window.
final class FreeWindowClippingTests: XCTestCase {
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        // 2026-07-14 00:00 UTC, a whole number of quarter hours.
        Date(timeIntervalSince1970: 1_783_987_200 + TimeInterval(hour * 3_600 + minute * 60))
    }

    func testWindowInProgressStartsNow() {
        let windows = [FreeWindow(startAt: at(9), endAt: at(12))]
        XCTAssertEqual(
            windows.upcoming(now: at(10, 7), minimum: 15 * 60),
            [FreeWindow(startAt: at(10, 15), endAt: at(12))]
        )
        XCTAssertEqual(windows.upcoming(now: at(10, 15), minimum: 15 * 60).first?.startAt, at(10, 15))
    }

    func testFinishedWindowIsDropped() {
        let later = FreeWindow(startAt: at(14, 10), endAt: at(15))
        let windows = [FreeWindow(startAt: at(9), endAt: at(10)), later]
        XCTAssertEqual(windows.upcoming(now: at(10), minimum: 15 * 60), [later], "A future window is left as it was")
    }

    func testTooShortRemainderIsDropped() {
        let windows = [FreeWindow(startAt: at(9), endAt: at(10, 20)), FreeWindow(startAt: at(13), endAt: at(14))]
        XCTAssertEqual(windows.upcoming(now: at(10, 7), minimum: 15 * 60).map(\.startAt), [at(13)])
        XCTAssertTrue(windows.upcoming(now: at(10, 7), minimum: 2 * 3_600).isEmpty)
    }

    func testStaleSuggestionNeverStartsInThePast() {
        let candidate = TaskFreeWindowCandidate(
            taskID: UUID(),
            taskTitle: "Write spec",
            estimate: 30 * 60,
            window: FreeWindow(startAt: at(9), endAt: at(12))
        )
        XCTAssertEqual(candidate.startAt(notBefore: at(8)), at(9))
        XCTAssertEqual(candidate.startAt(notBefore: at(10, 7)), at(10, 15))
    }

    /// The Rest menu stores the original window's id; the block still has to
    /// start after now.
    func testChosenRestWindowIsMatchedThenClipped() throws {
        let chosen = FreeWindow(startAt: at(9), endAt: at(12))
        var snapshot = PlanDaySnapshot(
            day: PlanningDay(year: 2026, month: 7, day: 14, timeZoneIdentifier: "UTC"),
            capacity: CapacityBudget(
                workingDuration: 0,
                fixedCalendarDuration: 0,
                internalFixedDuration: 0,
                bufferDuration: 0,
                plannedEstimatedDuration: 0,
                missingEstimateCount: 0
            ),
            commitments: [],
            blocks: [],
            plannedTasks: [],
            unscheduledTasks: [],
            generatedAt: at(8)
        )
        snapshot.freeWindows = [chosen, FreeWindow(startAt: at(14), endAt: at(15))]

        let scenario = MinimumViableDayScenarioBuilder.make(
            from: snapshot,
            selection: MinimumViableDaySelection(restWindowID: chosen.id),
            now: at(10, 7)
        )

        XCTAssertEqual(try XCTUnwrap(scenario.preview.blocks.first).startAt, at(10, 15))
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    func testDropInThePastSnapsToNow() {
        XCTAssertEqual(PlanCanvasDropResolver.notBeforeNow(at(9), now: at(10, 7), calendar: utc), at(10, 15))
        XCTAssertEqual(
            PlanCanvasDropResolver.notBeforeNow(at(9), now: at(23, 50), calendar: utc),
            at(23, 50),
            "The next quarter hour is tomorrow, so the drop stays on today"
        )
        // A block at 11:00 dragged two hours up stops at 10:15.
        XCTAssertEqual(
            PlanCanvasDropResolver.minutesNotBeforeNow(-120, from: at(11), now: at(10, 7), calendar: utc),
            -45
        )
        XCTAssertEqual(
            PlanCanvasDropResolver.minutesNotBeforeNow(0, from: at(9), now: at(10, 7), calendar: utc),
            0,
            "Holding a block that has started does not move it"
        )
    }

    func testDropLaterTodayIsUnchanged() {
        XCTAssertEqual(PlanCanvasDropResolver.notBeforeNow(at(14), now: at(10, 7), calendar: utc), at(14))
        XCTAssertEqual(
            PlanCanvasDropResolver.minutesNotBeforeNow(30, from: at(11), now: at(10, 7), calendar: utc),
            30
        )
        let yesterday = at(9).addingTimeInterval(-86_400)
        XCTAssertEqual(PlanCanvasDropResolver.notBeforeNow(yesterday, now: at(10, 7), calendar: utc), yesterday)
    }

    func testLaterTodayNeverCrossesMidnight() {
        let block = InternalTimeBlock(title: "Write spec", startAt: at(9), endAt: at(10))
        func start(_ windows: [FreeWindow], now: Date) -> Date? {
            PlanLaterToday.start(for: block, windows: windows, now: now, calendar: utc)
        }

        XCTAssertEqual(start([FreeWindow(startAt: at(14), endAt: at(16))], now: at(11)), at(14))
        XCTAssertEqual(start([], now: at(20)), at(20, 15), "After working hours, but it still ends today")
        XCTAssertEqual(start([], now: at(22, 45)), at(23), "Ending at midnight is still today")
        XCTAssertNil(start([], now: at(22, 50)))
        XCTAssertNil(
            start([FreeWindow(startAt: at(33), endAt: at(35))], now: at(23, 30)),
            "Tomorrow's free time is not later today"
        )
    }

    func testLaterTodayIsNotOfferedWhenTodayIsFull() {
        let proposal = PlanRepairProposal(
            id: UUID(),
            trigger: .missedPlannedWork,
            taskID: nil,
            timeBlockID: UUID(),
            actions: [.resume, .moveLaterToday, .leaveUnchanged],
            explanation: "This time block has passed.",
            createdAt: at(10)
        )
        XCTAssertEqual(
            PlanRepairDeck.visibleActions(for: proposal, laterTodayFits: false),
            [.resume, .leaveUnchanged]
        )
    }
}
