import XCTest
@testable import LifeBoard

/// What a tap on open time offers, and what the Anytime row carries to the canvas.
@MainActor
final class PlanOpenTimeDraftTests: XCTestCase {
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        // 2026-07-14 00:00 UTC, a whole number of quarter hours.
        Date(timeIntervalSince1970: 1_783_987_200 + TimeInterval(hour * 3_600 + minute * 60))
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    private func draft(_ window: FreeWindow, tapped: Date, now: Date) -> PlanOpenTimeDraft? {
        PlanOpenTimeDraft(tapped: tapped, in: window, now: now, calendar: utc)
    }

    private func task(_ title: String, minutes: Double? = nil, ready: Bool = true) -> PlanningTaskSummary {
        let id = UUID()
        return PlanningTaskSummary(
            id: id,
            title: title,
            estimatedDuration: minutes.map { $0 * 60 },
            metadata: PlanningTaskMetadata(taskID: id),
            dependenciesReady: ready
        )
    }

    func testZoomedCanvasRechecksOccupancyAtTheSelectedMinute() throws {
        let window = FreeWindow(startAt: at(10), endAt: at(12))
        let lanes = PlanCanvasColumns.placements(for: [
            .init(id: "A", title: "A", start: at(8), end: at(9)),
            .init(id: "B", title: "B", start: at(8, 15), end: at(9, 30))
        ])
        XCTAssertEqual(lanes["A"]?.laneCount, 2)
        XCTAssertNotEqual(lanes["A"]?.lane, lanes["B"]?.lane)
        let tasks = (1...8).map { task("Task \($0)") }
        let snapshot = PlanDaySnapshot(
            day: PlanningDay(date: at(0), timeZone: utc.timeZone, calendar: utc),
            capacity: CapacityBudget(workingDuration: 0, fixedCalendarDuration: 0, internalFixedDuration: 0,
                bufferDuration: 0, plannedEstimatedDuration: 0, missingEstimateCount: 0),
            commitments: [], blocks: [], plannedTasks: tasks + [tasks[0]], unscheduledTasks: tasks, generatedAt: at(8)
        )
        XCTAssertEqual(PlanAnytimeRow.tasks(from: snapshot, calendar: utc).map(\.id), tasks.map(\.id))
        for height: CGFloat in [62.25, 127.75] {
            let tap = PlanCanvasGeometry.openTimeTap(
                y: (height * 10.25).nextDown, hourHeight: height, after: at(0), calendar: utc
            )
            let proposal = try XCTUnwrap(draft(window, tapped: tap, now: at(8)))
            XCTAssertEqual(proposal.start, at(10, 15))
            let length = TimeInterval(proposal.defaultMinutes * 60)
            XCTAssertEqual(proposal.start.addingTimeInterval(length), at(11, 15))
            XCTAssertTrue(PlanOpenTimeDraft.canPlace(start: proposal.start, duration: length, in: [window], now: at(9)))
            let occupied = [FreeWindow(startAt: at(10), endAt: at(11))]
            XCTAssertFalse(PlanOpenTimeDraft.canPlace(start: proposal.start, duration: length, in: occupied, now: at(9)))
            XCTAssertEqual(Set(proposal.tasks(from: snapshot, calendar: utc).map(\.id)).count, PlanOpenTimeDraft.taskLimit)
        }
    }

    func testStartsAtTheTappedQuarterHour() {
        let window = FreeWindow(startAt: at(13), endAt: at(17))
        let value = draft(window, tapped: at(14, 22), now: at(9))
        XCTAssertEqual(value?.start, at(14, 15))
        XCTAssertEqual(value?.room, 2.75 * 3_600)
    }

    func testNeverStartsInThePast() {
        let window = FreeWindow(startAt: at(9), endAt: at(12))
        XCTAssertEqual(draft(window, tapped: at(9, 20), now: at(10, 7))?.start, at(10, 15))
        XCTAssertEqual(draft(window, tapped: at(9, 20), now: at(18, 5))?.start, at(18, 15), "Ended earlier today")
        XCTAssertNil(draft(window, tapped: at(9, 20), now: at(33)), "A day that has gone by")
    }

    func testStaysInsideTheOpenTime() {
        let window = FreeWindow(startAt: at(9, 10), endAt: at(10))
        XCTAssertEqual(draft(window, tapped: at(9, 12), now: at(8))?.start, at(9, 10), "Not the 9:00 before it")
        let late = draft(window, tapped: at(9, 58), now: at(8))
        XCTAssertEqual(late?.start, at(9, 45))
        XCTAssertEqual(late?.minuteChoices, [15])
    }

    func testOffersOnlyLengthsThatFit() {
        let short = draft(FreeWindow(startAt: at(9), endAt: at(9, 50)), tapped: at(9), now: at(8))
        XCTAssertEqual(short?.minuteChoices, [15, 25, 45])
        XCTAssertEqual(short?.defaultMinutes, 45)
        let long = draft(FreeWindow(startAt: at(9), endAt: at(17)), tapped: at(9), now: at(8))
        XCTAssertEqual(long?.minuteChoices, [15, 25, 45, 60])
        XCTAssertEqual(long?.defaultMinutes, 60)
    }

    func testListsReadyTasksThatFitFirstAndLeavesOutPlacedOnes() throws {
        let long = task("Long", minutes: 120)
        let quick = task("Quick", minutes: 15)
        let waiting = task("Waiting", minutes: 15, ready: false)
        let placed = task("Placed", minutes: 15)
        let snapshot = PlanDaySnapshot(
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
            blocks: [InternalTimeBlock(title: "Placed", startAt: at(15), endAt: at(16), taskID: placed.id)],
            plannedTasks: [],
            unscheduledTasks: [long, waiting, quick, placed],
            generatedAt: at(8)
        )
        let value = try XCTUnwrap(draft(FreeWindow(startAt: at(9), endAt: at(10)), tapped: at(9), now: at(8)))
        XCTAssertEqual(value.tasks(from: snapshot, calendar: utc).map(\.title), ["Quick", "Long"])
    }

    func testTheGhostIsAsLongAsTheTask() {
        XCTAssertEqual(PlanCanvasDrag.duration(of: task("Deck", minutes: 90)), 90 * 60)
        XCTAssertEqual(PlanCanvasDrag.duration(of: task("Call mom")), 30 * 60)
        XCTAssertEqual(PlanCanvasDrag.duration(of: task("Text back", minutes: 5)), 15 * 60, "The shortest block saved")
    }

    func testADragCarriesItsTaskUntilTheDrop() {
        let drag = PlanCanvasDrag()
        let first = task("Deck", minutes: 90)
        let second = task("Call mom", minutes: 20)
        _ = PlanCanvasDrag.provider(for: first, in: drag)
        XCTAssertEqual(drag.carried?.taskID, first.id)
        _ = PlanCanvasDrag.provider(for: second, in: drag)
        XCTAssertEqual(drag.carried?.duration, 20 * 60, "Not the last drag's length")
        drag.end()
        XCTAssertNil(drag.carried)
    }

    func testAnytimeShowsThreeThenACount() {
        let tasks = (1...7).map { task("Task \($0)") }
        let parts = PlanAnytimeChips.split(tasks)
        XCTAssertEqual(parts.shown.map(\.title), ["Task 1", "Task 2", "Task 3"])
        XCTAssertEqual(parts.rest.count, 4)
        XCTAssertTrue(PlanAnytimeChips.split(Array(tasks.prefix(3))).rest.isEmpty)
    }

    func testChipsAndTheirCountAlwaysAddUp() {
        let tasks = (1...7).map { task("Task \($0)") }
        XCTAssertEqual(PlanAnytimeChips.chipCounts(for: 7), [3, 2, 1])
        XCTAssertEqual(PlanAnytimeChips.chipCounts(for: 2), [2, 1])
        for count in PlanAnytimeChips.chipCounts(for: tasks.count) {
            let parts = PlanAnytimeChips.split(tasks, showing: count)
            XCTAssertEqual(parts.shown.count, count)
            XCTAssertEqual(parts.shown + parts.rest, tasks)
        }
    }
}
