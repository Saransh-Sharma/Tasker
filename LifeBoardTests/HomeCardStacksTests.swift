import LifeBoardContracts
import LifeBoardDomain
import XCTest
@testable import LifeBoard

@MainActor
final class HomeCardStacksTests: XCTestCase {
    private let base = Date(timeIntervalSinceReferenceDate: 805_000_000)

    func testNowAndDeadlinesKeepIndependentSelectionsUntilARealReturn() {
        let early = NowSelector.TaskItem(id: UUID(), title: "A")
        let chosen = NowSelector.TaskItem(id: UUID(), title: "B")
        let event = NowSelector.Event(
            id: "meeting", title: "Review", startAt: base.addingTimeInterval(1_860), endAt: base.addingTimeInterval(3_600)
        )
        let input = NowSelector.Input(events: [event], tasks: [chosen, early])
        let deadlines = [UUID(), UUID(), UUID()]
        var now = HomeStackSelection<HomeNowID>()
        var due = HomeStackSelection<UUID>()
        let first = NowSelector.choices(input, now: base)
        XCTAssertEqual(first.first, NowSelector.select(input, now: base))
        now.update(first.map(HomeNowID.init))
        due.update(deadlines)
        now.turn(1, from: .task(early.id), among: first.map(HomeNowID.init))
        XCTAssertEqual(now.selected, .task(chosen.id))
        XCTAssertEqual(due.selected, deadlines.first)
        due.turn(-1, from: deadlines[0], among: deadlines)
        let next = NowSelector.choices(input, now: base.addingTimeInterval(60))
        XCTAssertEqual(next.first, .event(event))
        now.update(next.map(HomeNowID.init))
        due.update(deadlines.reversed().map { $0 })
        XCTAssertEqual(now.selected, .task(chosen.id))
        XCTAssertEqual(due.selected, deadlines.last)
        now.update(next.map(HomeNowID.init), recommend: true)
        XCTAssertEqual(now.selected, .event(event.id))
        XCTAssertEqual(due.selected, deadlines.last)
        due.update(deadlines, recommend: true)
        XCTAssertEqual(due.selected, deadlines.first)
    }

    func testReturnWaitsForLoadedVisibleHomeAndTheEndOfInteractions() {
        let state = HomeCardStacks()
        let task = HomeNowID.task(UUID())
        let event = HomeNowID.event("Town hall")
        let deadline = UUID()
        let previous = UUID()
        state.now.update([task])
        state.deadlines.update([previous])
        func refresh(_ visible: Bool = true) {
            state.recommendIfNeeded(nowIDs: [event, task], deadlineIDs: [deadline, previous], at: base, visible: visible)
        }
        state.leave()
        refresh()
        XCTAssertEqual(state.now.selected, task)
        state.finishedRead()
        refresh(false)
        state.isPaging = true
        refresh()
        state.isPaging = false
        state.deadlineReaderFocus = true
        refresh()
        state.deadlineReaderFocus = false
        state.isStarting = true
        refresh()
        state.isStarting = false
        XCTAssertTrue(state.needsRecommendation)
        XCTAssertEqual(state.now.selected, task)
        XCTAssertEqual(state.deadlines.selected, previous)
        refresh()
        XCTAssertEqual(state.now.selected, event)
        XCTAssertEqual(state.deadlines.selected, deadline)
        state.now.turn(1, from: event, among: [event, task])
        refresh()
        XCTAssertEqual(state.now.selected, task)
        XCTAssertEqual(state.deadlines.selected, deadline)
    }

    func testDeadlineFactsUseOnlyFreshOpenTimeBeforeTheDeadline() {
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: base).addingTimeInterval(32_400)
        let due = now.addingTimeInterval(7_200)
        var snapshot = PlanDayProjectionInputs(
            tasks: [], allBlocks: [], workingProfile: nil, calendarContext: .init(authorization: .authorized),
            calendarState: .fresh(fetchedAt: now), calendar: calendar, now: now
        ).snapshot(for: PlanningDay(date: now))
        snapshot.workingIntervals = [DateInterval(start: now, duration: 10_800)]
        snapshot.freeWindows = [
            FreeWindow(startAt: now.addingTimeInterval(-600), endAt: now.addingTimeInterval(1_800)),
            FreeWindow(startAt: now.addingTimeInterval(3_600), endAt: due.addingTimeInterval(1_800))
        ]
        XCTAssertEqual(HomeDeadlineFacts.freeTime(before: due, now: now, plan: snapshot), 5_400)
        snapshot.calendarState = .offlineCached(fetchedAt: now)
        XCTAssertNil(HomeDeadlineFacts.freeTime(before: due, now: now, plan: snapshot))
        snapshot.calendarState = .fresh(fetchedAt: now)
        snapshot.calendarAuthorization = .denied
        XCTAssertNil(HomeDeadlineFacts.freeTime(before: due, now: now, plan: snapshot))
    }

    func testInvalidChoiceCannotRetargetAStaleTurn() {
        var state = HomeStackSelection<Int>()
        state.update([])
        XCTAssertNil(state.selected)
        state.update([1])
        state.turn(1, from: 1, among: [1])
        XCTAssertEqual(state.selected, 1)
        state.update([1, 2, 3])
        state.turn(1, from: 1, among: [1, 2, 3])
        state.update([3, 1, 2])
        XCTAssertEqual(state.selected, 2)
        state.update([3, 1])
        state.turn(1, from: 2, among: [3, 1])
        XCTAssertEqual(state.selected, 3)
        state.update([])
        XCTAssertNil(state.selected)
    }

    func testOnlyEligibleCardsCanBeBrowsedAndFocusOwnsTheStack() {
        let long = NowSelector.Event(id: "long", title: "Conference", startAt: base, endAt: base.addingTimeInterval(20_000))
        let dose = NowSelector.Dose(id: UUID(), scheduledAt: base)
        let task = NowSelector.TaskItem(id: UUID(), title: "Draft")
        var input = NowSelector.Input(events: [long], doses: [dose], tasks: [task])
        XCTAssertEqual(NowSelector.choices(input, now: base), [.task(task)])
        input.permitsSensitiveContent = true
        XCTAssertEqual(NowSelector.choices(input, now: base), [.dose(dose), .task(task)])
        for ended in [true, false] {
            let focus = NowSelector.Focus(sessionID: UUID(), taskID: task.id, hasEnded: ended)
            input.focus = focus
            XCTAssertEqual(NowSelector.choices(input, now: base), [ended ? .focusEnded(focus) : .focusRunning(focus)])
        }
    }

    func testHiddenAndUnavailableTasksAreNotOtherPages() {
        let now = Date()
        let tasks = (0..<5).map { value in
            let id = UUID()
            return PlanningTaskSummary(id: id, title: "\(value)", dueDate: now, metadata: .init(taskID: id))
        }
        var pool = tasks
        pool[0].metadata.availability = .paused
        pool[1].metadata.unscheduledDisposition = .someday
        pool[2].dependenciesReady = false
        pool[3].metadata.startDay = PlanningDay(date: now.addingTimeInterval(100_000))
        XCTAssertEqual(NowTaskPool.today(in: pool, now: now).ready.map(\.id), [pool[4].id])
    }

    func testCancelledDeclinedAndFreeEventsNeverTakeAPlace() {
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: base).addingTimeInterval(32_400)
        var events = (0..<4).map { index in
            CalendarCommitment(id: "\(index)", calendarID: "work", title: "\(index)", startAt: now,
                               endAt: now.addingTimeInterval(600), isAllDay: false)
        }
        events[0].eventState = .cancelled
        events[1].participation = .declined
        events[2].availability = "1"
        let inputs = PlanDayProjectionInputs(
            tasks: [], allBlocks: [], workingProfile: nil, calendarContext: .init(authorization: .authorized, commitments: events),
            calendarState: .fresh(fetchedAt: now), calendar: calendar, now: now
        )
        XCTAssertEqual(inputs.snapshot(for: PlanningDay(date: now)).commitments.map(\.id), ["3"])
    }
}
