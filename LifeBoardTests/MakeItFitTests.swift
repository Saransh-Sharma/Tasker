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

        draft.move(review.id, to: .tomorrow)
        XCTAssertTrue(draft.fit.fits)
        XCTAssertEqual(draft.fit.finishTime, at(18))
        XCTAssertEqual(draft.movedCount, 1)
        XCTAssertEqual(FitCopy.primary(moved: draft.movedCount, startsFocus: false), "Move 1 task")
        XCTAssertTrue(FitCopy.headline(draft.fit).hasPrefix("Fits · done by "))

        draft.move(review.id, to: .today)
        XCTAssertEqual(draft.fit.over, 45 * 60)
        XCTAssertFalse(draft.canApply)
        XCTAssertEqual(FitCopy.headline(draft.fit), "45m over")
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
