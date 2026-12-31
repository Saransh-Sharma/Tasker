import LifeBoardDomain
import XCTest
@testable import LifeBoard

@MainActor
final class PlanWeekActionTests: XCTestCase {
    func testRelativeThirdMoveAsksAndCancelDoesNotWrite() async throws {
        let fixture = try MoveTestStore()
        let id = try await movedTwice(fixture)
        let store = await plan(fixture)
        let task = try XCTUnwrap(store.task(for: id))
        let before = try await fixture.stored(id)
        let receipts = try await fixture.appliedReceipts().count
        await store.move(task, to: PlanningDay(date: fixture.day(1)), asShift: true)
        XCTAssertEqual(store.weekMoveQuestion?.taskID, id)
        XCTAssertEqual(store.weekMoveQuestion?.moveCount, 2)
        store.weekMoveQuestion = nil
        let after = try await fixture.stored(id)
        let finalReceipts = try await fixture.appliedReceipts().count
        XCTAssertEqual(after, before)
        XCTAssertEqual(finalReceipts, receipts)
    }

    func testPickedThirdMoveResetsCountPreservesFutureDateAndUndoesOnce() async throws {
        let fixture = try MoveTestStore()
        let id = try await movedTwice(fixture)
        let store = await plan(fixture)
        let task = try XCTUnwrap(store.task(for: id))
        let before = try await fixture.stored(id)
        await store.move(task, to: PlanningDay(date: fixture.day(0)))
        XCTAssertNil(store.receipt)
        await store.move(task, to: PlanningDay(date: fixture.day(2)))
        let moved = try await fixture.stored(id)
        XCTAssertNil(store.weekMoveQuestion)
        XCTAssertEqual(moved.planning.planningDay?.startDate(), fixture.day(2))
        XCTAssertEqual(moved.state.moveCount, 0)
        XCTAssertEqual(moved.state.dueDate, fixture.day(5))
        XCTAssertNotNil(store.receipt)
        let undone = await store.undoLastMutation()
        XCTAssertTrue(undone)
        let after = try await fixture.stored(id)
        XCTAssertEqual(after, before)
    }

    func testFirstShiftTakesArrivedDeadlineAndUndoRestoresIt() async throws {
        let fixture = try MoveTestStore()
        let id = try await fixture.makeTask(planned: 0, due: fixture.day(-1))
        let store = await plan(fixture)
        let before = try await fixture.stored(id)
        await store.move(try XCTUnwrap(store.task(for: id)), to: PlanningDay(date: fixture.day(1)), asShift: true)
        let moved = try await fixture.stored(id)
        XCTAssertNil(store.weekMoveQuestion)
        XCTAssertEqual(moved.state.moveCount, 1)
        XCTAssertEqual(moved.state.dueDate, fixture.day(1))
        let undone = await store.undoLastMutation()
        XCTAssertTrue(undone)
        let after = try await fixture.stored(id)
        XCTAssertEqual(after, before)
    }

    func testFitsAndDropEachUndoOnlyTheirNewBlock() async throws {
        let estimates: [TimeInterval?] = [nil, 30 * 60]
        for estimate in estimates {
            let fixture = try MoveTestStore()
            let id = try await fixture.makeTask(planned: 1, due: fixture.day(5))
            let first = fixture.time(8, on: 1)
            try await fixture.makeBlock(for: id, at: first)
            let store = await plan(fixture)
            await store.select(day: PlanningDay(date: fixture.day(1)))
            let window = FreeWindow(startAt: fixture.time(11, on: 1), endAt: fixture.time(12, on: 1))
            let added = await store.addAgendaBlock(taskID: id, in: window, estimate: estimate)
            let repeatTap = await store.addAgendaBlock(taskID: id, in: window, estimate: estimate)
            XCTAssertTrue(added)
            XCTAssertFalse(repeatTap)
            XCTAssertNotNil(store.receipt)
            let receipts = try await fixture.appliedReceipts()
            XCTAssertEqual(receipts.count, 1)
            let starts = try await fixture.blockStarts()
            XCTAssertEqual(starts.sorted(), [first, window.startAt])
            let undone = await store.undoLastMutation()
            XCTAssertTrue(undone)
            let restored = try await fixture.blockStarts()
            XCTAssertEqual(restored, [first])
        }
    }

    func testExpiredFitCannotOverrunTheWindow() async throws {
        let fixture = try MoveTestStore()
        let id = try await fixture.makeTask(planned: 0, due: nil)
        let store = await plan(fixture)
        let window = FreeWindow(startAt: fixture.time(9, on: 0), endAt: fixture.time(10, on: 0))
        let now = window.startAt.addingTimeInterval(31 * 60)
        let added = await store.addAgendaBlock(taskID: id, in: window, estimate: 30 * 60, now: now)
        XCTAssertFalse(added)
        XCTAssertNil(store.receipt)
    }

    private func movedTwice(_ fixture: MoveTestStore) async throws -> UUID {
        let id = try await fixture.makeTask(planned: 0, due: fixture.day(5))
        _ = try await fixture.moves.move(taskIDs: [id], to: .day(fixture.day(1)))
        _ = try await fixture.moves.move(taskIDs: [id], to: .day(fixture.day(0)))
        return id
    }

    private func plan(_ fixture: MoveTestStore) async -> PlanStore {
        let store = PlanStore(
            planningRepository: fixture.planning,
            blockRepository: fixture.planning,
            calendarRepository: StubDayCalendarRepository()
        )
        await store.load()
        return store
    }
}