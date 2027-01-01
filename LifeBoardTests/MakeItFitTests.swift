import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class MakeItFitTests: XCTestCase {
    private let calendar = Calendar.current

    private func summary(_ title: String, id: UUID = UUID(), minutes: Double?) -> PlanningTaskSummary {
        PlanningTaskSummary(
            id: id, title: title, estimatedDuration: minutes.map { $0 * 60 }, metadata: PlanningTaskMetadata(taskID: id)
        )
    }

    private func at(_ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: Date())! }

    func testChoicesProtectFixedWorkAndRereadCapacity() throws {
        var fixed = summary("Call", minutes: 30)
        fixed.metadata.commitmentLevel = .mustDo
        let small = summary("Email", minutes: 15)
        let large = summary("Outline", minutes: 45)
        var day = FitDay(now: at(17), tasks: [fixed, small, large], workingHours: [.init(start: at(9), end: at(18))])
        var draft = FitDraft(day: day)
        let option = try XCTUnwrap(draft.suggestions.first)
        XCTAssertEqual(option.ids, [large.id])
        draft.preview(option)
        XCTAssertEqual(draft.movedCount, 1)
        XCTAssertTrue(draft.fit.fits)
        XCTAssertTrue(draft.matches(day))
        day.workingHours = [.init(start: at(9), end: at(17))]
        XCTAssertFalse(draft.matches(day))
        day.tasks.removeAll { $0.metadata.commitmentLevel != .mustDo }
        XCTAssertTrue(FitDraft(day: day).suggestions.isEmpty)
    }

    func testFixedBlockCannotMoveWithFlexibleTasksOrCountAsRelief() {
        let fixed = summary("Meet", minutes: 45)
        let task = summary("Write", minutes: 30)
        let block = InternalTimeBlock(title: "Meet", startAt: at(16), endAt: at(17), taskID: fixed.id, isFixed: true)
        var draft = FitDraft(day: FitDay(now: at(15), tasks: [fixed, task], blocks: [block]))
        draft.move(fixed.id, to: .tomorrow)
        draft.move(task.id, to: .tomorrow)
        XCTAssertEqual(draft.changes.map(\.taskID), [task.id])
        XCTAssertEqual(draft.freedTime, 1800)
    }

    func testRemainderUpdatesAsRowsChange() {
        let spec = summary("Write spec", minutes: 60)
        let review = summary("Review deck", minutes: 45)
        let rent = summary("Pay rent", minutes: nil)
        var draft = FitDraft(day: FitDay(
            now: at(17), tasks: [spec, review, rent], workingHours: [DateInterval(start: at(9), end: at(18))]
        ))
        XCTAssertEqual(draft.fit.over, 45 * 60)
        XCTAssertFalse(draft.fit.fits)
        XCTAssertFalse(draft.canApply, "Nothing has been chosen")
        XCTAssertEqual(FitCopy.headline(draft.fit), "At least 45m over · 1 task not estimated")

        draft.move(review.id, to: .tomorrow)
        XCTAssertFalse(draft.fit.fits)
        XCTAssertEqual(draft.fit.missingEstimateCount, 1)
        XCTAssertTrue(FitCopy.headline(draft.fit).contains("estimated · 1 task not estimated"))
        XCTAssertFalse(FitCopy.spokenHeadline(draft.fit).contains("Fits"))
        XCTAssertEqual(draft.movedCount, 1)
        XCTAssertEqual(FitCopy.primary(moved: draft.movedCount, startsFocus: false), "Move 1 task")
        draft.move(rent.id, to: .tomorrow)
        XCTAssertTrue(draft.fit.fits)
        XCTAssertEqual(draft.fit.finishTime, at(18))
        XCTAssertTrue(FitCopy.headline(draft.fit).hasPrefix("Fits · done by "))

        draft.move(rent.id, to: .today)
        draft.move(review.id, to: .today)
        XCTAssertEqual(draft.fit.over, 45 * 60)
        XCTAssertFalse(draft.canApply)
        draft.setEstimate(15 * 60, for: rent.id)
        XCTAssertEqual(FitCopy.headline(draft.fit), "1h over")
    }

    func testUnknownTimeNeverConfirmsFit() {
        let call = summary("Call", minutes: nil)
        let trip = summary("Trip", minutes: 0)
        var day = FitDay(now: at(17), tasks: [call, trip], workingHours: [.init(start: at(9), end: at(18))])
        var draft = FitDraft(day: day)
        XCTAssertFalse(draft.fit.fits)
        XCTAssertEqual(FitCopy.headline(draft.fit), "2 tasks not estimated")
        XCTAssertNil(FitCapacity(day))
        draft.setEstimate(15 * 60, for: call.id)
        XCTAssertFalse(draft.fit.fits)
        draft.setEstimate(25 * 60, for: trip.id)
        XCTAssertTrue(draft.fit.fits)
        day = draft.day
        day.workingHours = []
        XCTAssertNil(FitCapacity(day))
        XCTAssertFalse(FitDraft(day: day).fit.fits)
        XCTAssertEqual(FitCopy.headline(FitDraft(day: day).fit), "No working hours set")
    }

    func testComposerCostRequiresPlannedDayAndDurationAndOnlyReportsExcess() throws {
        let now = at(17)
        let day = FitDay(now: now, tasks: [summary("Deck", minutes: 45)], workingHours: [.init(start: at(9), end: at(18))])
        let capacity = try XCTUnwrap(FitCapacity(day))
        func draft(_ date: Date?, _ minutes: Double?) -> ParsedCapture {
            ParsedCapture(cleanTitle: "Call", dueDate: date, isAllDay: true, matchedText: nil, duration: minutes.map { $0 * 60 })
        }
        let over = try XCTUnwrap(capacity.excess(for: draft(now, 55), now: now))
        XCTAssertEqual(over, 40 * 60)
        XCTAssertEqual(FitCopy.cost(on: now, over: over), "\(now.formatted(.dateTime.weekday(.wide))) · 40m over")
        XCTAssertNil(capacity.excess(for: draft(now, 15), now: now))
        XCTAssertNil(capacity.excess(for: draft(calendar.date(byAdding: .day, value: 1, to: now), 55), now: now))
        XCTAssertNil(FitCapacity.requestedDay(draft(nil, 55), now: now))
        XCTAssertNil(FitCapacity.requestedDay(draft(now, nil), now: now))
        XCTAssertNil(FitCapacity.requestedDay(draft(now, 0), now: now))
        var deadline = draft(now, 55)
        deadline.isDeadlineOnly = true
        XCTAssertNil(FitCapacity.requestedDay(deadline, now: now))
    }

    func testFutureDayCostCountsWorkAndOverlappingAppointmentsOnce() throws {
        let now = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: at(17)))
        let event = PlanningFixedCommitment(id: "booking", title: "Booking", startAt: at(10), endAt: at(11), source: .externalCalendar)
        let day = FitDay(now: at(9), tasks: [summary("Deck", minutes: 45)], fixed: [event, event],
                         workingHours: [.init(start: at(9), end: at(11))])
        let capacity = try XCTUnwrap(FitCapacity(day))
        let draft = ParsedCapture(cleanTitle: "Call", dueDate: at(9), isAllDay: true, matchedText: nil, duration: 55 * 60)
        XCTAssertEqual(capacity.excess(for: draft, now: now), 40 * 60)
    }

    func testApplyIsOneUndo() async throws {
        let store = try MoveTestStore()
        let fit = FitPlanUseCase(moves: store.moves, ledger: store.planning)
        let arrived = try await store.makeTask(planned: 0, due: store.day(0))
        let ahead = try await store.makeTask(planned: 0, due: store.day(9))
        let released = try await store.makeTask(planned: 0, due: nil)
        try await store.makeBlock(for: ahead, at: store.time(15, on: 0))
        let ids = [arrived, ahead, released]
        let before = try await store.moves.tasks(ids: ids)

        let result = try await fit.apply([
            FitDecision(taskID: arrived, destination: .tomorrow),
            FitDecision(taskID: ahead, destination: .day(store.day(3))),
            FitDecision(taskID: released, destination: .someday)
        ], now: store.time(10, on: 0))

        let moved = try await store.moves.tasks(ids: ids)
        XCTAssertEqual(moved.map { $0.planning.planningDay?.startDate() }, [store.day(1), store.day(3), nil])
        XCTAssertEqual(moved.map(\.state.dueDate), [store.day(1), store.day(9), nil], "Only an arrived deadline moves")
        XCTAssertEqual(moved.map(\.state.moveCount), [1, 1, 1])
        let blocks = try await store.blockStarts()
        XCTAssertEqual(blocks, [store.time(15, on: 3)])
        XCTAssertEqual(result.receiptText, "3 tasks moved")
        let receipts = try await store.appliedReceipts()
        XCTAssertEqual(receipts.map(\.id), [try XCTUnwrap(result.receiptID)])

        try await store.moves.undo(result)
        let after = try await store.moves.tasks(ids: ids)
        XCTAssertEqual(after, before)
        let restored = try await store.blockStarts()
        XCTAssertEqual(restored, [store.time(15, on: 0)])
    }

    func testOnePlaceIsNamedInTheReceipt() async throws {
        let store = try MoveTestStore()
        let id = try await store.makeTask(planned: 0, due: nil)
        let result = try await FitPlanUseCase(moves: store.moves, ledger: store.planning)
            .apply([FitDecision(taskID: id, destination: .tomorrow)], now: store.time(10, on: 0))
        XCTAssertEqual(result.receiptText, "Moved to Tomorrow")
    }
}
