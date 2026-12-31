import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Every place in Plan that moves a task: a deadline still ahead stays, one
/// that has arrived goes along (or is cleared when the task leaves every day),
/// and one Undo puts all of it back.
@MainActor
final class PlanMoveAdoptionTests: XCTestCase {
    private var store: MoveTestStore!

    override func setUp() async throws { store = try MoveTestStore() }

    // MARK: Week drop and arrow keys

    func testWeekDropKeepsAFutureDeadline() async throws {
        let (ids, plan) = try await planned(due: [5])
        await plan.move(try XCTUnwrap(plan.task(for: ids[0])), to: day(1))
        try await assertDeadlines(ids, [5], on: 1)
        XCTAssertEqual(plan.receipt?.message, "Moved to Tomorrow")
    }

    func testWeekDropMovesAnArrivedDeadline() async throws {
        let (ids, plan) = try await planned(due: [0])
        await plan.move(try XCTUnwrap(plan.task(for: ids[0])), to: day(1))
        try await assertDeadlines(ids, [1], on: 1)
        try await assertUndoRestores(ids, due: [0], in: plan)
    }

    // MARK: Row menus and the backlog selection (the Move sheet)

    func testMoveSheetReceiptUndoesTheMoveItNames() async throws {
        let (ids, plan) = try await planned(due: [5, 0])
        let result = try await store.moves.move(taskIDs: ids, to: .tomorrow)
        plan.adoptMove(result)
        XCTAssertEqual(plan.receipt?.id, result.receiptID)
        XCTAssertEqual(plan.receipt?.message, "2 tasks moved to Tomorrow")
        try await assertDeadlines(ids, [5, 1], on: 1)
        try await assertUndoRestores(ids, due: [5, 0], in: plan)
    }

    // MARK: Week workspace

    func testWorkspacePlaceKeepsAFutureDeadlineAndMovesAnArrivedOne() async throws {
        let (ids, plan) = try await planned(due: [5, 0])
        for id in ids {
            let placed = await plan.place(try XCTUnwrap(plan.task(for: id)), on: day(1))
            XCTAssertTrue(placed)
        }
        try await assertDeadlines(ids, [5, 1], on: 1)
    }

    func testWorkspacePlaceAllKeepsAFutureDeadlineAndMovesAnArrivedOne() async throws {
        let (ids, plan) = try await planned(due: [5, 0])
        let placed = await plan.placeAll(Set(ids), on: day(1))
        XCTAssertTrue(placed)
        try await assertDeadlines(ids, [5, 1], on: 1)
        try await assertUndoRestores(ids, due: [5, 0], in: plan)
    }

    func testWorkspaceSpreadKeepsAFutureDeadlineAndMovesAnArrivedOne() async throws {
        let (ids, plan) = try await planned(due: [5, 0])
        let spread = await plan.applySpread(WeeklySpreadPlan(
            placements: ids.map { WeeklySpreadPlacement(taskID: $0, day: day(2)) }, unplacedTaskIDs: []
        ))
        XCTAssertTrue(spread)
        try await assertDeadlines(ids, [5, 2], on: 2)
        try await assertUndoRestores(ids, due: [5, 0], in: plan)
    }

    func testWorkspaceReleaseKeepsAFutureDeadlineAndClearsAnArrivedOne() async throws {
        let (ids, plan) = try await planned(due: [5, 0])
        let released = await plan.releaseToSomeday(Set(ids))
        XCTAssertTrue(released)
        try await assertDeadlines(ids, [5, nil], on: nil)
        try await assertUndoRestores(ids, due: [5, 0], in: plan)
    }

    func testWorkspaceUnplaceKeepsAFutureDeadlineAndClearsAnArrivedOne() async throws {
        let (ids, plan) = try await planned(due: [5, 0])
        for id in ids { await plan.unplace(try XCTUnwrap(plan.task(for: id))) }
        try await assertDeadlines(ids, [5, nil], on: nil)
    }

    // MARK: Repair deck

    func testRepairToAnotherDayKeepsAFutureDeadlineAndMovesAnArrivedOne() async throws {
        let (ids, plan) = try await planned(due: [5, 0])
        for id in ids { await repair(id, .moveToAnotherDay, in: plan) }
        try await assertDeadlines(ids, [5, 1], on: 1)
    }

    func testRepairUnscheduleKeepsAFutureDeadlineAndClearsAnArrivedOne() async throws {
        let (ids, plan) = try await planned(due: [5, 0])
        for id in ids { await repair(id, .defer, in: plan) }
        try await assertDeadlines(ids, [5, nil], on: nil)
    }

    // MARK: Make it fit

    func testMakeItFitKeepsAFutureDeadlineAndMovesAnArrivedOne() async throws {
        let (ids, plan) = try await planned(due: [5, 0])
        let choices = Dictionary(uniqueKeysWithValues: ids.map { ($0, MakeItFitDestination.tomorrow) })
        var expected = CommitmentRealismEngine.snapshot(from: try XCTUnwrap(plan.daySnapshot))
        var result = await plan.applyMakeItFit(choices: choices, expectedSnapshot: expected)
        // The free time shrinks by the minute, so one refresh is allowed.
        if case .stale(let fresh) = result {
            expected = fresh
            result = await plan.applyMakeItFit(choices: choices, expectedSnapshot: expected)
        }
        XCTAssertEqual(result, .applied(changedCount: 2))
        try await assertDeadlines(ids, [5, 1], on: 1)
        try await assertUndoRestores(ids, due: [5, 0], in: plan)
    }

    // MARK: Task library batch

    func testLibraryBatchKeepsAFutureDeadlineAndMovesAnArrivedOne() async throws {
        let (ids, _) = try await planned(due: [5, 0])
        let batch = TaskBatchMutationCoordinator(tasks: store.tasks, planning: store.planning)
        let receipt = try await batch.apply(TaskBatchMutationRequest(taskIDs: Set(ids), mutation: .deferTo(day(1))))
        try await assertDeadlines(ids, [5, 1], on: 1)
        try await batch.undo(receipt)
        try await assertDeadlines(ids, [5, 0], on: 0)
    }

    func testLibraryArchiveKeepsAFutureDeadlineAndClearsAnArrivedOne() async throws {
        let (ids, _) = try await planned(due: [5, 0])
        let batch = TaskBatchMutationCoordinator(tasks: store.tasks, planning: store.planning)
        _ = try await batch.apply(TaskBatchMutationRequest(taskIDs: Set(ids), mutation: .archive))
        try await assertDeadlines(ids, [5, nil], on: nil)
    }

    // MARK: Inbox

    func testInboxFilingKeepsAFutureDeadlineAndMovesAnArrivedOne() async throws {
        let (ids, _) = try await planned(due: [5, 0])
        let inbox = makeInbox()
        await inbox.adoptMove(try await store.moves.move(taskIDs: ids, to: .tomorrow))
        XCTAssertEqual(inbox.lastSummary, "2 tasks moved to Tomorrow")
        try await assertDeadlines(ids, [5, 1], on: 1)
        await inbox.undoLast()
        XCTAssertNil(inbox.lastSummary)
        try await assertDeadlines(ids, [5, 0], on: 0)
    }

    func testInboxReferenceKeepsAFutureDeadlineAndClearsAnArrivedOne() async throws {
        let (ids, _) = try await planned(due: [5, 0])
        let inbox = makeInbox()
        await inbox.apply(.batch(ids.map { .setDisposition(taskID: $0, before: .inbox, after: .reference) }))
        try await assertDeadlines(ids, [5, nil], on: nil)
        await inbox.undoLast()
        try await assertDeadlines(ids, [5, 0], on: 0)
    }

    // MARK: Changes that are not moves

    func testAPinOrWaitingLeavesAnArrivedDeadlineAlone() async throws {
        let (ids, plan) = try await planned(due: [-1])
        await plan.updateTask(try XCTUnwrap(plan.task(for: ids[0])), preserveDay: true, commitment: .mustDo)
        await plan.updateTask(try XCTUnwrap(plan.task(for: ids[0])), preserveDay: true, availability: .waiting)
        try await assertDeadlines(ids, [-1], on: 0)
        let task = try await store.stored(ids[0])
        XCTAssertEqual(task.state.moveCount, 0)
    }

    // MARK: Home

    func testWelcomeBackKeepsAFutureDeadlineAndClearsAnArrivedOne() async throws {
        let (ids, plan) = try await planned(due: [5, -20])
        let home = HomeLifeOSProjectionStore(
            planningRepository: store.planning, trackRepository: nil, phaseIIRepository: nil,
            calendarRepository: StubDayCalendarRepository()
        )
        let saved = await home.setAside(ids.compactMap(plan.task(for:)))
        XCTAssertTrue(saved)
        try await assertDeadlines(ids, [5, nil], on: nil)
        let undone = await home.undoSetAside()
        XCTAssertTrue(undone)
        try await assertDeadlines(ids, [5, -20], on: 0)
    }

    // MARK: Helpers

    private func planned(due offsets: [Int]) async throws -> ([UUID], PlanStore) {
        var ids: [UUID] = []
        for offset in offsets { ids.append(try await store.makeTask(planned: 0, due: store.day(offset))) }
        let plan = PlanStore(
            planningRepository: store.planning,
            blockRepository: store.planning,
            calendarRepository: StubDayCalendarRepository(),
            scenarioCoordinator: DefaultPlanningScenarioCoordinator(planning: store.planning, mutations: store.planning)
        )
        await plan.load()
        return (ids, plan)
    }

    private func makeInbox() -> InboxStore {
        InboxStore(
            reader: InboxReader(repository: store.planning),
            planningRepository: store.planning,
            mutationRepository: store.planning
        )
    }

    private func repair(_ id: UUID, _ action: PlanRepairAction, in plan: PlanStore) async {
        plan.previewRepair(
            PlanRepairProposal(
                id: UUID(), trigger: .overloadedWindow, taskID: id, timeBlockID: nil,
                actions: [action], explanation: "", createdAt: Date()
            ),
            action: action
        )
        await plan.applyPendingScenario()
        XCTAssertNil(plan.errorMessage)
    }

    private func day(_ offset: Int) -> PlanningDay { PlanningDay(date: store.day(offset)) }

    private func assertDeadlines(
        _ ids: [UUID], _ due: [Int?], on planned: Int?, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        let stored = try await store.moves.tasks(ids: ids)
        XCTAssertEqual(stored.map(\.state.dueDate), due.map { $0.map(store.day) }, file: file, line: line)
        XCTAssertEqual(
            stored.map { $0.planning.planningDay?.startDate() },
            ids.map { _ in planned.map(store.day) },
            file: file, line: line
        )
    }

    private func assertUndoRestores(_ ids: [UUID], due: [Int], in plan: PlanStore) async throws {
        let undone = await plan.undoLastMutation()
        XCTAssertTrue(undone)
        try await assertDeadlines(ids, due, on: 0)
    }
}
