import XCTest
@testable import LifeBoard

/// Which finished focus sessions the day canvas draws, what they are called,
/// and that spent time is never booked time.
@MainActor
final class PlanPastFocusTests: XCTestCase {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    private let day = PlanningDay(year: 2026, month: 7, day: 14, timeZoneIdentifier: "UTC")

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        // 2026-07-14 00:00 UTC.
        Date(timeIntervalSince1970: 1_783_987_200 + TimeInterval(hour * 3_600 + minute * 60))
    }

    private func session(
        _ start: Date,
        minutes: Double,
        taskID: UUID? = nil,
        blockID: UUID? = nil,
        paused: TimeInterval = 0
    ) -> FocusSessionV2 {
        FocusSessionV2(
            taskID: taskID,
            timeBlockID: blockID,
            targetDuration: 1_800,
            state: .ended,
            startedAt: start,
            endedAt: start.addingTimeInterval(minutes * 60 + paused),
            accumulatedPauseDuration: paused
        )
    }

    func testOnlyThatDaysFinishedSessionsBecomeBlocks() {
        let morning = session(at(9), minutes: 30)
        let afternoon = session(at(14, 10), minutes: 25, paused: 3_600)
        let running = FocusSessionV2(targetDuration: 1_800, startedAt: at(16))
        let history = PlanFocusHistory(sessions: [
            afternoon, running, session(at(-10), minutes: 30), session(at(30), minutes: 30),
            session(at(11), minutes: 0.5), morning
        ])
        let blocks = history.blocks(on: day, calendar: utc)
        XCTAssertEqual(blocks.map(\.id), [morning.id, afternoon.id])
        XCTAssertEqual(blocks.last?.startAt, at(14, 10), "Its real start")
        XCTAssertEqual(blocks.last?.endAt, at(14, 35), "The time focused, not the time paused")
    }

    func testASessionOverMidnightIsOnBothDays() {
        let late = session(at(23, 45), minutes: 30)
        let history = PlanFocusHistory(sessions: [late])
        let next = PlanningDay(year: 2026, month: 7, day: 15, timeZoneIdentifier: "UTC")
        XCTAssertEqual(history.blocks(on: day, calendar: utc).map(\.id), [late.id])
        XCTAssertEqual(history.blocks(on: next, calendar: utc).map(\.id), [late.id])
    }

    func testTheWeekKeepsItsOwnEndedSessions() {
        let inside = session(at(9), minutes: 30)
        let over = session(at(-1, 45), minutes: 30)
        let all = [inside, over, session(at(-3), minutes: 30), session(at(200), minutes: 30),
                   FocusSessionV2(targetDuration: 1_800, startedAt: at(10))]
        XCTAssertEqual(
            PlanFocusHistory.sessions(all, from: at(0), to: at(168)).map(\.id),
            [inside.id, over.id]
        )
    }

    func testBlocksAreNamedAndOnlyALivingTaskOpens() {
        let task = UUID()
        let gone = UUID()
        let planned = UUID()
        let history = PlanFocusHistory(
            sessions: [
                session(at(9), minutes: 30, taskID: task),
                session(at(10), minutes: 30, taskID: gone),
                session(at(11), minutes: 30, blockID: planned)
            ],
            taskTitles: [task: "Write spec"],
            blockTitles: [planned: "Deep work"]
        )
        let blocks = history.blocks(on: day, calendar: utc)
        XCTAssertEqual(blocks.map(\.title), ["Write spec", "Focus", "Deep work"])
        XCTAssertEqual(blocks.map(\.taskID), [task, nil, nil])
    }

    func testSpokenLabelNamesTheTaskAndTheTime() {
        let start = Calendar.current.date(from: DateComponents(year: 2026, month: 7, day: 14, hour: 14, minute: 10)) ?? at(14, 10)
        func block(_ title: String) -> FocusTimelineBlock {
            FocusTimelineBlock(
                id: UUID(), taskID: nil, timeBlockID: nil, title: title,
                startAt: start, endAt: start.addingTimeInterval(1_800)
            )
        }
        let time = start.formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(PlanPastFocusLayout.spokenLabel(block("Write spec")), "Focused 30 min on Write spec, \(time)")
        XCTAssertEqual(PlanPastFocusLayout.spokenLabel(block("Focus")), "Focused 30 min, \(time)")
    }

    func testAgendaRowNamesTheTaskOnce() {
        func block(_ title: String) -> FocusTimelineBlock {
            FocusTimelineBlock(
                id: UUID(), taskID: nil, timeBlockID: nil, title: title, startAt: at(9), endAt: at(9, 30)
            )
        }
        XCTAssertEqual(PlanPastFocusLayout.rowText(block("Write spec")), "Focus · Write spec · 30 min")
        XCTAssertEqual(PlanPastFocusLayout.rowText(block("Focus")), "Focus · 30 min")
    }

    func testAgendaListsASessionOnTheDayItStarted() {
        let late = session(at(-1, 45), minutes: 30)
        let morning = session(at(9), minutes: 30)
        let blocks = PlanFocusHistory(sessions: [late, morning]).blocks(on: day, calendar: utc)
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(PlanPastFocusLayout.started(on: day, blocks, calendar: utc).map(\.id), [morning.id])
    }

    func testFinishedFocusIsNotAnOverlap() {
        let planned = InternalTimeBlock(title: "Write spec", startAt: at(9), endAt: at(10))
        let snapshot = PlanDaySnapshot(
            day: day,
            capacity: CapacityBudget(
                workingDuration: 0,
                fixedCalendarDuration: 0,
                internalFixedDuration: 0,
                bufferDuration: 0,
                plannedEstimatedDuration: 0,
                missingEstimateCount: 0
            ),
            commitments: [],
            blocks: [planned],
            plannedTasks: [],
            unscheduledTasks: [],
            generatedAt: at(12)
        )
        let canvas = PlanDayTimeCanvas(
            snapshot: snapshot,
            taskForID: { _ in nil },
            createBlock: { _, _, _, _ in },
            addBlock: { _, _, _, _ in true },
            moveBlock: { _, _ in },
            resizeBlock: { _, _ in },
            resizeBlockEdges: { _, _, _ in },
            splitBlock: { _ in },
            deleteBlock: { _ in },
            startFocus: { _ in },
            pastFocus: PlanFocusHistory(sessions: [session(at(9), minutes: 30, blockID: planned.id)])
                .blocks(on: day, calendar: utc)
        )
        XCTAssertEqual(canvas.pastFocus.count, 1)
        XCTAssertEqual(canvas.columnItems.count, 1, "Only the planned block takes a column")
        XCTAssertFalse(canvas.conflicts(
            start: planned.startAt, end: planned.endAt, excludingCommitmentID: nil, excludingBlockID: planned.id
        ))
    }

    func testShortSessionsStayApartAndCardsMakeRoom() {
        let frames = PlanPastFocusLayout.frames(tops: [100, 120], heights: [30, 30], gap: 3)
        XCTAssertEqual(frames, [100...117, 120...150])
        XCTAssertTrue(PlanPastFocusLayout.overlaps(110...140, frames))
        XCTAssertFalse(PlanPastFocusLayout.overlaps(150...200, frames), "Touching edges share nothing")
        XCTAssertEqual(PlanPastFocusLayout.cardWidth(beside: 300), 220)
    }
}
