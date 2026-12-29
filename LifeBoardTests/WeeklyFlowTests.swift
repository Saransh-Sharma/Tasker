import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class WeeklyFlowTests: XCTestCase {
    private let suite = "weekly-flow-tests"
    private var store: WeeklyFlowTestStore!

    override func setUpWithError() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        store = try WeeklyFlowTestStore(defaults: defaults)
    }

    override func tearDown() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        store = nil
    }

    // MARK: The door

    func testOneDoorNamesTheNextStep() async throws {
        XCTAssertEqual(WeeklyDoor.next(isReviewed: false, hasRecords: true).title, "Review week")
        XCTAssertEqual(WeeklyDoor.next(isReviewed: true, hasRecords: true).title, "Plan week")
        XCTAssertEqual(WeeklyDoor.next(isReviewed: false, hasRecords: false).title, "Plan week")

        let empty = try await store.repository.door(for: store.weeks).door
        XCTAssertEqual(empty, .plan)
        _ = try await store.makeTask("Pay rent")
        let due = try await store.repository.door(for: store.weeks).door
        XCTAssertEqual(due, .review)
        _ = try await store.repository.finish(WeeklyReviewEntry(), weeks: store.weeks, now: Date())
        let reviewed = try await store.repository.door(for: store.weeks).door
        XCTAssertEqual(reviewed, .plan)
    }

    /// The last two days review the week they are in; before that, the one that
    /// ended.
    func testTheWeekDueTurnsOverWithTwoDaysLeft() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Kolkata"))
        func day(_ month: Int, _ day: Int, hour: Int = 0) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
        }
        // Friday Dec 18 2026, then Saturday Dec 19, in weeks that start Monday.
        let friday = WeeklyFlowWeeks.resolve(now: try day(12, 18, hour: 23), weekStartsOn: .monday, calendar: calendar)
        XCTAssertEqual(friday.reviewed.start, try day(12, 7))
        XCTAssertEqual(friday.planned.start, try day(12, 14))
        XCTAssertEqual(friday.firstPlannableDay(now: try day(12, 18, hour: 23), calendar: calendar), try day(12, 18))
        let saturday = WeeklyFlowWeeks.resolve(now: try day(12, 19), weekStartsOn: .monday, calendar: calendar)
        XCTAssertEqual(saturday.reviewed.start, try day(12, 14))
        XCTAssertEqual(saturday.planned.start, try day(12, 21))
        XCTAssertEqual(saturday.reviewed.end, saturday.planned.start)
    }

    // MARK: The five steps

    func testTheWeekFitsInSevenTaps() {
        let ids = (0..<6).map { _ in UUID() }
        var flow = WeeklyFlow(unfinished: ids)
        // 1: the door. 2 to 4: the review.
        flow.handle(.next)
        flow.handle(.allToNextWeek)
        XCTAssertEqual(flow.commitTitle, "Move 6 tasks")
        flow.handle(.commit)
        XCTAssertEqual(flow.step, .commit)
        flow.handle(.saved(moved: 6))
        XCTAssertEqual(flow.step, .plan)
        XCTAssertEqual(flow.reviewReceipt, "Week reviewed · 6 moved")
        // 5: one placement. 6 and 7: Done, Finish.
        flow.handle(.finish(placed: 9))
        XCTAssertEqual(flow.step, .done)
        XCTAssertEqual(flow.planReceipt, "Week planned · 9 placed")
    }

    func testAnEventOffItsStepChangesNothing() {
        let id = UUID()
        var flow = WeeklyFlow(unfinished: [id])
        flow.handle(.commit)
        flow.handle(.choose(id, .later))
        XCTAssertEqual(flow, WeeklyFlow(unfinished: [id]))
        flow.handle(.next)
        flow.handle(.choose(UUID(), .drop))
        XCTAssertEqual(flow.toMove, 0)
        XCTAssertEqual(flow.commitTitle, "Finish review")
        flow.handle(.choose(id, .drop))
        flow.handle(.commit)
        flow.handle(.couldNotSave)
        XCTAssertEqual(flow.step, .sort)
        XCTAssertEqual(flow.decisions, [id: .drop])
    }

    // MARK: Focus

    @MainActor
    func testFocusIsCarriedFromReviewToPlan() async throws {
        let flow = WeeklyFlowStore(repository: store.repository, weeks: store.weeks)
        await flow.load()
        flow.next()
        flow.focus = "  Ship the beta "
        let committed = await flow.commit()
        XCTAssertTrue(committed)

        // The field the planner reads, and the review's own copy without a label.
        let planned = try await store.plan(startingAt: store.weeks.planned.start)
        XCTAssertEqual(planned?.focusStatement, "Ship the beta")
        XCTAssertEqual(flow.saved?.review.nextWeekPrepNotes, "Ship the beta")

        let undone = await flow.undoReview()
        XCTAssertTrue(undone)
        let restored = try await store.plan(startingAt: store.weeks.planned.start)
        XCTAssertNil(restored?.focusStatement)
        XCTAssertEqual(flow.focus, "  Ship the beta ")
    }

    func testOldReviewsStillGiveTheirFocus() async throws {
        XCTAssertEqual(
            WeeklyFocusNote.focus(in: "Intention: Ship the beta\nMinimum viable week: Two calls\nProtected: Friday"),
            "Ship the beta"
        )
        XCTAssertEqual(WeeklyFocusNote.focus(in: "Intention: Ship\nthe beta\nProtected: Friday"), "Ship\nthe beta")
        XCTAssertNil(WeeklyFocusNote.focus(in: "Protected: Friday"))
        XCTAssertEqual(WeeklyFocusNote.focus(in: "Ship the beta"), "Ship the beta")
        XCTAssertNil(WeeklyFocusNote.focus(in: " \n "))
        XCTAssertNil(WeeklyFocusNote.focus(in: nil))

        let plan = try await store.savePlan(startingAt: store.weeks.reviewed.start)
        try await store.saveReview(WeeklyReview(
            weeklyPlanID: plan.id, nextWeekPrepNotes: "Intention: Ship the beta\nProtected: Friday"
        ))
        let carried = try await store.repository.focus(for: store.weeks)
        XCTAssertEqual(carried, "Ship the beta")
    }

    // MARK: More

    /// Everything the old review asked is still asked, and lands where it did.
    @MainActor
    func testMoreKeepsEveryOldAnswer() async throws {
        let taskID = try await store.makeTask("Pay rent")
        let finding = FrictionFinding(
            taskID: taskID, deferredCountAtDetection: 3, replanCountAtDetection: 0, evidence: [],
            selectedReason: .scopeTooLarge, intervention: .reduceScope, reviewAfter: Date().addingTimeInterval(-60)
        )
        let _: FrictionFinding = try await withCheckedThrowingContinuation { continuation in
            store.friction.saveFinding(finding) { continuation.resume(with: $0) }
        }
        let flow = WeeklyFlowStore(repository: store.repository, weeks: store.weeks)
        await flow.load()
        XCTAssertEqual(flow.moreCount, 6)
        XCTAssertEqual(flow.followUp?.taskTitle, "Pay rent")
        let answered = await flow.answerFollowUp(.helped)
        XCTAssertTrue(answered)
        XCTAssertNil(flow.followUp)
        XCTAssertEqual(flow.moreCount, 5)

        flow.lessons = "Start earlier"
        flow.rating = 4
        flow.smallest = "Two calls"
        flow.protected = "Friday"
        flow.focus = "Ship the beta"
        flow.next()
        let committed = await flow.commit()
        XCTAssertTrue(committed)
        XCTAssertEqual(flow.saved?.review.lessons, "Start earlier")
        XCTAssertEqual(flow.saved?.review.perceivedWeekRating, 4)
        XCTAssertEqual(
            flow.saved?.review.nextWeekPrepNotes,
            "Intention: Ship the beta\nMinimum viable week: Two calls\nProtected: Friday"
        )

        let reopened = WeeklyFlowStore(repository: store.repository, weeks: store.weeks)
        await reopened.load()
        XCTAssertEqual(reopened.smallest, "Two calls")
        XCTAssertEqual(reopened.protected, "Friday")
        XCTAssertEqual(reopened.focus, "Ship the beta")
        XCTAssertEqual(reopened.rating, 4)
    }

    // MARK: Moving

    @MainActor
    func testAllToNextWeekIsOneUndo() async throws {
        var ids: [UUID] = []
        for index in 0..<6 {
            ids.append(try await store.makeTask("Task \(index)", due: index == 0 ? store.weeks.planned.end : nil))
        }
        let before = try await store.moves.tasks(ids: ids)
        let flow = WeeklyFlowStore(repository: store.repository, weeks: store.weeks)
        await flow.load()
        XCTAssertEqual(Set(flow.tasks.map(\.id)), Set(ids))
        flow.next()
        flow.allToNextWeek()
        let committed = await flow.commit()
        XCTAssertTrue(committed)

        let moved = try await store.moves.tasks(ids: ids)
        XCTAssertEqual(Set(moved.map { $0.planning.planningDay?.startDate() }), [store.weeks.planned.start])
        XCTAssertEqual(moved[0].state.dueDate, store.weeks.planned.end)
        let applied = try await store.appliedReceipts()
        XCTAssertEqual(applied.count, 1)

        let undone = await flow.undoReview()
        XCTAssertTrue(undone)
        let after = try await store.moves.tasks(ids: ids)
        XCTAssertEqual(after, before)
        let left = try await store.appliedReceipts()
        XCTAssertTrue(left.isEmpty)
        let door = try await store.repository.door(for: store.weeks).door
        XCTAssertEqual(door, .review)
        XCTAssertEqual(flow.flow.step, .sort)
        XCTAssertEqual(flow.flow.toMove, 6)
    }

    func testThreePlacesShareOneReceipt() async throws {
        let next = try await store.makeTask("Next")
        let later = try await store.makeTask("Later")
        let someday = try await store.makeTask("Someday")
        let entry = WeeklyReviewEntry(decisions: [next: .carry, later: .later, someday: .drop])
        let saved = try await store.repository.finish(entry, weeks: store.weeks, now: Date())
        XCTAssertEqual(saved.move.taskIDs.count, 3)

        let stored = try await store.moves.tasks(ids: [next, later, someday])
        XCTAssertEqual(stored.map { $0.planning.planningDay?.startDate() }, [store.weeks.planned.start, nil, nil])
        XCTAssertEqual(stored.map(\.planning.unscheduledDisposition), [.inbox, .inbox, .someday])
        let applied = try await store.appliedReceipts()
        XCTAssertEqual(applied.count, 1)
    }

    // MARK: Undoing the plan

    func testThePlanUndoesNewestFirstAndForgetsWhatWasUndone() {
        let ids = (0..<3).map { _ in UUID() }
        var log = WeeklyPlacementLog()
        log.record(ids[0], placed: 1)
        log.record(ids[1], placed: 4)
        log.record(ids[1], placed: 4)
        log.record(ids[2])
        log.record(nil, placed: 9)
        XCTAssertEqual(log.placed, 5)
        XCTAssertEqual(log.undoOrder, [ids[2], ids[1], ids[0]])
        log.remove(ids[1])
        XCTAssertEqual(log.placed, 1)
        XCTAssertEqual(WeeklyFlow.planReceipt(placed: 0), "Week planned")
    }
}
