import CoreData
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Runs against the real planning ledger, because the promise is that one
/// persisted receipt undoes the plan, the deadline and the move count together.
final class MoveTaskUseCaseTests: XCTestCase {
    private var tasks: CoreDataTaskDefinitionRepository!
    private var planning: CoreDataPlanningRepository!
    private var reader: CoreDataMovableTaskReader!
    private var move: MoveTaskUseCase!
    private let calendar = Calendar.current
    /// 10:00 today.
    private var now: Date { calendar.date(bySettingHour: 10, minute: 0, second: 0, of: Date())! }

    override func setUpWithError() throws {
        let container = NSPersistentContainer(name: "MoveTaskUseCaseTests", managedObjectModel: try PersistenceTestModel.model())
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { failure = $1 }
        if let failure { throw failure }
        tasks = CoreDataTaskDefinitionRepository(container: container)
        planning = CoreDataPlanningRepository(container: container)
        reader = CoreDataMovableTaskReader(container: container, planning: planning)
        move = MoveTaskUseCase(reader: reader, ledger: planning, blocks: planning)
    }

    func testClearDayWaitsForCurrentPlanAndRestoresBacklog() async throws {
        let id = try await makeTask(planned: nil, due: nil, estimate: 20 * 60)
        let before = try await reader.movableTasks(ids: [id])
        let open = try await planning.fetchOpenPlanningTasks()
        let choices = HomeTaskReview.anytime.eligible(open, now: now)
        XCTAssertEqual(choices.map(\.id), [id])
        let result = try await move.moveReviewed(try XCTUnwrap(choices.first), to: .anytime, now: now)
        XCTAssertEqual(result.taskIDs, [id])
        let added = try await reader.movableTasks(ids: [id])
        XCTAssertTrue(added[0].isPlanned(on: now, calendar: calendar))
        XCTAssertEqual(added[0].estimatedDuration, 1200)
        XCTAssertEqual(added[0].state, before[0].state)
        let allBlocks = try await blocks()
        XCTAssertTrue(allBlocks.isEmpty)
        let remaining = try await planning.fetchOpenPlanningTasks()
        XCTAssertTrue(HomeTaskReview.anytime.eligible(remaining, now: now).isEmpty)
        let relaunched = MoveTaskUseCase(reader: reader, ledger: planning, blocks: planning)
        try await relaunched.undo(result)
        let restored = try await reader.movableTasks(ids: [id])
        XCTAssertEqual(restored, before)
        let backlog = try await planning.fetchOpenPlanningTasks()
        XCTAssertEqual(HomeTaskReview.anytime.eligible(backlog, now: now).map(\.id), [id])
    }

    func testEarlierReviewKeepsEligibleSelectionAndProtectsNewerEdits() async throws {
        var ids: [UUID] = []
        for _ in 0..<4 { ids.append(try await makeTask(planned: -20, due: day(-20))) }
        let before = try await reader.movableTasks(ids: ids)
        let open = try await planning.fetchOpenPlanningTasks()
        let review = HomeTaskReview.earlier
        let selected = try XCTUnwrap(review.eligible(open, now: now).first { $0.id == ids[1] })
        let result = try await move.moveReviewed(selected, to: review, now: now)
        XCTAssertEqual(result.taskIDs, [ids[1]])
        let receipts = try await planning.fetchMutationReceipts(since: nil)
        XCTAssertEqual(receipts.filter { $0.state == .applied }.map(\.receipt.source), [review.rawValue])
        for _ in 0..<2 {
            let remaining = try await planning.fetchOpenPlanningTasks()
            XCTAssertEqual(Set(review.eligible(remaining, now: now).map(\.id)), Set([ids[0], ids[2], ids[3]]))
        }
        let moved = try await reader.movableTasks(ids: ids)
        XCTAssertTrue(moved[1].rests(as: .someday, calendar: calendar))
        for i in [0, 2, 3] { XCTAssertEqual(moved[i], before[i]) }
        try await move.undo(result)
        let restored = try await reader.movableTasks(ids: ids)
        XCTAssertEqual(restored, before)
        let second = try await move.moveReviewed(selected, to: review, now: now.addingTimeInterval(10))
        _ = try await move.move(taskIDs: [ids[1]], to: .day(day(3)), now: now.addingTimeInterval(30))
        do {
            try await move.undo(second)
            XCTFail("A newer edit must win over a restored Undo")
        } catch HomeTaskReviewError.changed {}
        let after = try await reader.movableTasks(ids: ids)
        XCTAssertTrue(after[1].isPlanned(on: day(3), calendar: calendar))
        for i in [0, 2, 3] { XCTAssertEqual(after[i], before[i]) }
    }

    func testFitBatchReplaysReceiptWithoutRepeatingSelectedMoves() async throws {
        let a = try await makeTask(planned: 0, due: day(4), estimate: 45 * 60)
        let b = try await makeTask(planned: 0, due: day(4), estimate: 30 * 60)
        _ = try await makeTask(planned: 0, due: day(4), estimate: 145 * 60)
        for _ in 0..<6 { _ = try await makeTask(planned: 0, due: nil) }
        let before = try await reader.movableTasks(ids: [a, b])
        let tasks = try await planning.fetchOpenPlanningTasks()
        let hours = DateInterval(start: now, duration: 3600)
        var preview = FitDraft(day: FitDay(now: now, tasks: tasks, workingHours: [hours]))
        XCTAssertEqual(preview.fit.over, 160 * 60)
        XCTAssertEqual(preview.fit.missingEstimateCount, 6)
        preview.move(a, to: .tomorrow)
        preview.move(b, to: .tomorrow)
        XCTAssertEqual(preview.fit.over, 85 * 60)
        try await makeBlock(for: a, at: now.addingTimeInterval(7200))
        try await makeBlock(for: b, at: now.addingTimeInterval(10800))
        let originalBlocks = try await blocks()
        let fit = FitPlanUseCase(moves: move, ledger: LostFitAcknowledgement(base: planning))
        let result = try await fit.apply(preview.changes, now: now)
        XCTAssertEqual(Set(result.taskIDs), Set([a, b]))
        let receipts = try await planning.fetchMutationReceipts(since: nil)
        XCTAssertEqual(receipts.map(\.id), [try XCTUnwrap(result.receiptID)])
        let saved = try await reader.movableTasks(ids: [a, b])
        XCTAssertEqual(saved.map(\.state.moveCount), [1, 1])
        XCTAssertEqual(saved.map(\.state.dueDate), [day(4), day(4)])
        try await move.undo(result)
        let restored = try await reader.movableTasks(ids: [a, b])
        let restoredBlocks = try await blocks()
        XCTAssertEqual(restored, before)
        XCTAssertEqual(restoredBlocks, originalBlocks)
    }

    func testFutureDeadlineStaysArrivedMoves() async throws {
        let ahead = try await makeTask(planned: 0, due: day(4))
        let arrived = try await makeTask(planned: 0, due: day(0))
        let passed = try await makeTask(planned: -2, due: day(-2).addingTimeInterval(17 * 60 * 60))

        _ = try await move.move(taskIDs: [ahead, arrived, passed], to: .tomorrow, now: now)

        let stored = try await reader.movableTasks(ids: [ahead, arrived, passed])
        XCTAssertEqual(stored.map(\.state.dueDate), [day(4), day(1), day(1).addingTimeInterval(17 * 60 * 60)])
        XCTAssertEqual(stored.map { $0.planning.planningDay?.startDate() }, [day(1), day(1), day(1)])
    }

    func testSeveralTasksAreOneUndo() async throws {
        let ids = [
            try await makeTask(planned: 0, due: day(0)),
            try await makeTask(planned: -1, due: nil),
            try await makeTask(planned: nil, due: day(-3))
        ]
        let before = try await reader.movableTasks(ids: ids)

        let result = try await move.move(taskIDs: ids, to: .tomorrow, now: now)

        XCTAssertEqual(result.taskIDs, ids)
        XCTAssertEqual(result.receiptText, "3 tasks moved to Tomorrow")
        let receipts = try await planning.fetchMutationReceipts(since: nil)
        XCTAssertEqual(receipts.map(\.id), [try XCTUnwrap(result.receiptID)])
        XCTAssertEqual(receipts.first?.state, .applied)

        try await move.undo(result)
        let after = try await reader.movableTasks(ids: ids)
        XCTAssertEqual(after, before)
    }

    func testSameDayIsANoOp() async throws {
        let id = try await makeTask(planned: 1, due: day(-1))
        let before = try await reader.movableTasks(ids: [id])

        for destination in [MoveDestination.tomorrow, .day(day(1))] {
            let result = try await move.move(taskIDs: [id], to: destination, now: now)
            XCTAssertEqual(result, .unchanged)
        }

        let after = try await reader.movableTasks(ids: [id])
        XCTAssertEqual(after, before)
        let receipts = try await planning.fetchMutationReceipts(since: nil)
        XCTAssertTrue(receipts.isEmpty)
    }

    func testMoveCountGoesUpOnceAndUndoRestoresIt() async throws {
        let id = try await makeTask(planned: 0, due: day(0), moveCount: 2)
        let result = try await move.move(taskIDs: [id, id], to: .day(day(3)), now: now)
        let moved = try await reader.movableTasks(ids: [id])
        XCTAssertEqual(moved.first?.state.moveCount, 3)

        try await move.undo(result)
        let restored = try await reader.movableTasks(ids: [id])
        XCTAssertEqual(restored.first?.state.moveCount, 2)
        XCTAssertEqual(restored.first?.state.dueDate, day(0))
    }

    func testMovingKeepsTheTimeOfDay() async throws {
        let start = day(0).addingTimeInterval(15 * 60 * 60)
        let id = try await makeTask(planned: 0, due: nil, start: start)
        _ = try await move.move(taskIDs: [id], to: .tomorrow, now: now)
        let stored = try await reader.movableTasks(ids: [id])
        XCTAssertEqual(stored.first?.state.scheduledStartAt, calendar.date(bySettingHour: 15, minute: 0, second: 0, of: day(1)))
        XCTAssertEqual(stored.first?.duration, 45 * 60)
    }

    func testLaterTodayRunsSeveralTasksBackToBack() async throws {
        let ids = [try await makeTask(planned: 0, due: nil), try await makeTask(planned: 0, due: nil)]
        let start = now.addingTimeInterval(6 * 60 * 60)
        _ = try await move.move(taskIDs: ids, to: .laterToday(start: start), now: now)
        let stored = try await reader.movableTasks(ids: ids)
        XCTAssertEqual(stored.map(\.state.scheduledStartAt), [start, start.addingTimeInterval(30 * 60)])
    }

    func testLettingGoAndFinishingAreNotMoves() async throws {
        let released = try await makeTask(planned: 0, due: day(2))
        let finished = try await makeTask(planned: 0, due: day(0))
        _ = try await move.move(taskIDs: [released], to: .letGo, now: now)
        let result = try await move.move(taskIDs: [finished], to: .alreadyDone, now: now)
        XCTAssertEqual(result.receiptText, "Marked done")

        let stored = try await reader.movableTasks(ids: [released, finished])
        XCTAssertEqual(stored[0].planning.unscheduledDisposition, .archived)
        XCTAssertEqual(stored[0].state.dueDate, day(2))
        XCTAssertTrue(stored[1].isComplete)
        XCTAssertEqual(stored.map(\.state.moveCount), [0, 0])
    }

    /// A task set aside must not keep reading as due; a deadline still ahead is
    /// a fact and stays.
    func testRestingClearsAnArrivedDeadlineAndKeepsAFutureOne() async throws {
        for destination in [MoveDestination.someday, .letGo] {
            let ids = [
                try await makeTask(planned: 0, due: day(4)),
                try await makeTask(planned: 0, due: day(0)),
                try await makeTask(planned: 0, due: day(-3))
            ]
            let before = try await reader.movableTasks(ids: ids)
            let result = try await move.move(taskIDs: ids, to: destination, now: now)
            let rested = try await reader.movableTasks(ids: ids)
            XCTAssertEqual(rested.map(\.state.dueDate), [day(4), nil, nil])
            try await move.undo(result)
            let after = try await reader.movableTasks(ids: ids)
            XCTAssertEqual(after, before)
        }
    }

    func testABlockMadeForTheTaskMovesAtItsClockTime() async throws {
        let id = try await makeTask(planned: 0, due: nil)
        let start = day(0).addingTimeInterval(15 * 60 * 60)
        try await makeBlock(for: id, at: start)
        try await makeBlock(for: nil, at: start)

        let result = try await move.move(taskIDs: [id], to: .tomorrow, now: now)
        let moved = try await blocks()
        XCTAssertEqual(moved.first { $0.taskID == id }?.startAt, calendar.date(byAdding: .day, value: 1, to: start))
        XCTAssertEqual(moved.first { $0.taskID == nil }?.startAt, start)
        let receipts = try await planning.fetchMutationReceipts(since: nil)
        XCTAssertEqual(receipts.count, 1)

        try await move.undo(result)
        let restored = try await blocks()
        XCTAssertEqual(restored.map(\.startAt), [start, start])
    }

    func testABlockIsRemovedWhenItsTimeHasPassedOrTheTaskLeavesEveryDay() async throws {
        let early = try await makeTask(planned: 1, due: nil)
        let shelved = try await makeTask(planned: 0, due: nil)
        try await makeBlock(for: early, at: day(1).addingTimeInterval(8 * 60 * 60))
        try await makeBlock(for: shelved, at: day(0).addingTimeInterval(15 * 60 * 60))

        // 8:00 has gone by at 10:00.
        let first = try await move.move(taskIDs: [early], to: .today, now: now)
        let second = try await move.move(taskIDs: [shelved], to: .someday, now: now)
        let left = try await blocks()
        XCTAssertTrue(left.isEmpty)

        try await move.undo(second)
        try await move.undo(first)
        let restored = try await blocks()
        XCTAssertEqual(restored.count, 2)
    }

    /// "Today" from Rescue, for a task already on today with an old deadline.
    func testSettlingInPlaceIsNotAMove() async throws {
        let late = try await makeTask(planned: 0, due: day(-3))
        let ahead = try await makeTask(planned: 0, due: day(3))
        let result = try await move.move(taskIDs: [late, ahead], to: .today, settlesInPlace: true, now: now)
        XCTAssertEqual(result.taskIDs, [late])
        let stored = try await reader.movableTasks(ids: [late, ahead])
        XCTAssertEqual(stored.map(\.state.dueDate), [day(0), day(3)])
        XCTAssertEqual(stored.map(\.state.moveCount), [0, 0])
    }

    /// Same rule as Someday, everywhere, the Move sheet included.
    func testUnscheduleClearsAnArrivedDeadlineAndKeepsAFutureOne() async throws {
        let ids = [
            try await makeTask(planned: 0, due: day(4)),
            try await makeTask(planned: 0, due: day(0)),
            try await makeTask(planned: nil, due: day(-1))
        ]
        let before = try await reader.movableTasks(ids: ids)
        let result = try await move.perform(.unschedule, taskIDs: ids, now: now)
        let unscheduled = try await reader.movableTasks(ids: ids)
        XCTAssertEqual(unscheduled.map(\.state.dueDate), [day(4), nil, nil])
        XCTAssertEqual(unscheduled.map(\.planning.planningDay), [nil, nil, nil])
        try await move.undo(result)
        let after = try await reader.movableTasks(ids: ids)
        XCTAssertEqual(after, before)
    }

    func testDeletingIsUndoable() async throws {
        let id = try await makeTask(planned: 0, due: nil)
        let before = try await reader.movableTasks(ids: [id])
        let result = try await move.perform(.delete, taskIDs: [id], now: now)
        let open = try await planning.fetchOpenPlanningTasks()
        XCTAssertTrue(open.isEmpty)
        try await move.undo(result)
        let after = try await reader.movableTasks(ids: [id])
        XCTAssertEqual(after, before)
    }

    func testReceiptsNameTheDestination() throws {
        let calendar = DayCloseTestSupport.calendar
        // Friday 31 July 2026.
        let now = DayCloseTestSupport.time(hour: 10)
        let monday = try XCTUnwrap(calendar.date(byAdding: .day, value: 3, to: now))
        XCTAssertEqual(MoveDestination.today.receiptText(now: now, calendar: calendar), "Planned for Today")
        XCTAssertEqual(MoveDestination.day(now).receiptText(now: now, calendar: calendar), "Planned for Today")
        XCTAssertEqual(MoveDestination.day(monday).receiptText(now: now, calendar: calendar), "Moved to Mon, Aug 3")
        XCTAssertEqual(MoveDestination.day(monday).receiptText(count: 3, now: now, calendar: calendar), "3 tasks moved to Monday")
        XCTAssertEqual(MoveDestination.someday.receiptText(now: now, calendar: calendar), "Moved to Someday")
        XCTAssertEqual(MoveDestination.letGo.receiptText(now: now, calendar: calendar), "Let go")
    }

    private func day(_ offset: Int) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: Date())!)
    }

    private func makeBlock(for taskID: UUID?, at start: Date) async throws {
        try await planning.saveTimeBlock(
            InternalTimeBlock(title: "Pay rent", startAt: start, endAt: start.addingTimeInterval(60 * 60), taskID: taskID)
        )
    }

    private func blocks() async throws -> [InternalTimeBlock] {
        try await planning.fetchTimeBlocks(from: .distantPast, to: .distantFuture)
    }

    private func makeTask(planned: Int?, due: Date?, start: Date? = nil, moveCount: Int = 0, estimate: TimeInterval? = nil) async throws -> UUID {
        var request = CreateTaskDefinitionRequest(title: "Pay rent", projectID: ProjectConstants.inboxProjectID)
        request.plannedDate = planned.map(day)
        request.dueDate = due
        request.scheduledStartAt = start
        request.scheduledEndAt = start?.addingTimeInterval(45 * 60)
        request.replanCount = moveCount
        request.estimatedDuration = estimate
        let task: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            tasks.create(request: request) { continuation.resume(with: $0) }
        }
        return task.id
    }
}

/// The store commits successfully, then loses the acknowledgement once.
private struct LostFitAcknowledgement: PlanningMutationRepository {
    struct Disconnected: Error {}
    let base: CoreDataPlanningRepository
    func prepare(_ change: PlanMutation, source: String, summary: String) async throws -> PlanMutationReceipt {
        try await base.prepare(change, source: source, summary: summary)
    }
    func apply(receiptID: UUID) async throws {
        try await base.apply(receiptID: receiptID)
        throw Disconnected()
    }
    func undo(receiptID: UUID) async throws { try await base.undo(receiptID: receiptID) }
    func hasAppliedReceipt(source: String) async throws -> Bool { try await base.hasAppliedReceipt(source: source) }
    func appliedReceiptSources(in sources: Set<String>) async throws -> Set<String> {
        try await base.appliedReceiptSources(in: sources)
    }
    func fetchMutationReceipts(since: Date?) async throws -> [PlanningReceiptRecord] {
        try await base.fetchMutationReceipts(since: since)
    }
}
