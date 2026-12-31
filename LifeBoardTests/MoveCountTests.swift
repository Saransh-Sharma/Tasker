import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// A move counts once, whichever screen made it, and the third one asks.
@MainActor
final class MoveCountTests: XCTestCase {
    private var store: MoveTestStore!
    private var fit: FitPlanUseCase!
    private var suiteName = ""

    override func setUp() async throws {
        store = try MoveTestStore()
        fit = FitPlanUseCase(moves: store.moves, ledger: store.planning)
        suiteName = "MoveCountTests.\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func testCloseToTomorrowCountsOnceAndUndoRestores() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(0))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let screen = DayCloseStore(
            reader: store.planning,
            scenarios: DefaultPlanningScenarioCoordinator(planning: store.planning, mutations: store.planning),
            day: PlanningDay(date: Date()),
            retrospectiveDay: nil,
            closureLog: DayLoopClosureLog(defaults: defaults),
            proposalSignalStore: SilentProposalSignalStore(),
            automaticStarts: DayOpenAutoStartLog(defaults: defaults)
        )
        screen.moveTasks = store.moves
        await screen.load()
        screen.record(.tomorrow, for: id)
        await screen.close()

        let closed = try await store.stored(id)
        XCTAssertEqual(closed.state.moveCount, 1)

        await screen.undoClose()
        let restored = try await store.stored(id)
        XCTAssertEqual(restored.state.moveCount, 0)
    }

    func testThirdMoveAsksAndAnyChoiceResets() async throws {
        let choices: [ThirdMoveChoice] = [.firstTenMinutes, .day(store.day(4)), .someday, .letGo]
        for choice in choices {
            let id = try await store.makeTask(planned: 0, due: nil)
            try await move(id, toDay: 1)
            var count = try await store.stored(id).state.moveCount
            XCTAssertFalse(ThirdMove.asks(moveCount: count), "The second move is silent")
            try await move(id, toDay: 0)
            count = try await store.stored(id).state.moveCount
            XCTAssertTrue(ThirdMove.asks(moveCount: count))

            var draft = FitDraft(day: FitDay(now: Date(), tasks: [summary(id)], moveCounts: [id: count]))
            draft.move(id, to: .tomorrow)
            XCTAssertTrue(draft.asks(id))
            XCTAssertFalse(draft.canApply, "It does not move silently")
            draft.answer(choice, for: id)
            XCTAssertFalse(draft.asks(id))
            XCTAssertTrue(draft.canApply)
            XCTAssertEqual(draft.focusTaskID, choice == .firstTenMinutes ? id : nil)

            let result = try await fit.apply(draft.changes)
            let answered = try await store.stored(id)
            XCTAssertEqual(answered.state.moveCount, 0, "\(choice)")

            try await store.moves.undo(result)
            let restored = try await store.stored(id)
            XCTAssertEqual(restored.state.moveCount, 2, "\(choice)")
        }
    }

    /// The Move sheet: one task asks, the other moves, and it is one Undo.
    func testMovingSeveralAsksOnlyAboutTheThirdMove() async throws {
        let tired = try await store.makeTask(planned: 0, due: nil)
        let fresh = try await store.makeTask(planned: 0, due: nil)
        try await move(tired, toDay: 1)
        try await move(tired, toDay: 0)

        let asked = try await fit.questions(moving: [tired, fresh], to: .tomorrow)
        XCTAssertEqual(asked.map(\.taskID), [tired])
        let unasked = try await fit.questions(moving: [tired, fresh], to: .someday)
        XCTAssertEqual(unasked, [], "Someday is already an answer")

        let result = try await fit.move(taskIDs: [tired, fresh], to: .tomorrow, answers: [tired: .someday])
        let moved = try await store.moves.tasks(ids: [tired, fresh])
        XCTAssertEqual(moved.map(\.state.moveCount), [0, 1])
        XCTAssertEqual(moved.map { $0.planning.planningDay?.startDate() }, [nil, store.day(1)])
        try await store.moves.undo(result)
        let restored = try await store.moves.tasks(ids: [tired, fresh])
        XCTAssertEqual(restored.map(\.state.moveCount), [2, 0])
    }

    func testARepairAsksBeforeTheThirdMove() async throws {
        let id = try await store.makeTask(planned: 0, due: nil)
        try await move(id, toDay: 1)
        try await move(id, toDay: 0)
        let plan = PlanStore(
            planningRepository: store.planning,
            blockRepository: store.planning,
            calendarRepository: StubDayCalendarRepository(),
            scenarioCoordinator: DefaultPlanningScenarioCoordinator(planning: store.planning, mutations: store.planning)
        )
        await plan.load()
        let proposal = PlanRepairProposal(
            id: UUID(), trigger: .missedPlannedWork, taskID: id, timeBlockID: nil,
            actions: [.moveToAnotherDay], explanation: "", createdAt: Date()
        )
        plan.previewRepair(proposal, action: .moveToAnotherDay)

        let question = await plan.thirdMoveQuestion()
        XCTAssertEqual(question?.taskID, id)
        let saved = await plan.answerThirdMove(.someday, taskID: id)
        XCTAssertTrue(saved)
        XCTAssertNil(plan.pendingScenario)
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.moveCount, 0)
        XCTAssertEqual(task.planning.unscheduledDisposition, .someday)

        let undone = await plan.undoLastMutation()
        XCTAssertTrue(undone)
        let restored = try await store.stored(id)
        XCTAssertEqual(restored.state.moveCount, 2)
    }

    func testSinceIsTheFirstMoveOfThisRun() async throws {
        let id = try await store.makeTask(planned: 0, due: nil)
        try await move(id, toDay: 1)
        try await move(id, toDay: 2)
        let records = try await store.appliedReceipts()
        let first = try XCTUnwrap(records.map(\.effectiveAt).min())
        var since = try await fit.movedSince([id])
        XCTAssertEqual(since[id], first)

        _ = try await fit.answer(.day(store.day(5)), taskID: id)
        since = try await fit.movedSince([id])
        XCTAssertNil(since[id], "The count started over")
    }

    func testFactLeavesOutADateNobodyRecorded() {
        XCTAssertEqual(ThirdMove.fact(moveCount: 2, since: nil), "Moved 3 times")
        XCTAssertTrue(ThirdMove.fact(moveCount: 2, since: Date()).hasPrefix("Moved 3 times · since "))
    }

    private func move(_ id: UUID, toDay offset: Int) async throws {
        _ = try await store.moves.move(taskIDs: [id], to: .day(store.day(offset)))
    }

    private func summary(_ id: UUID) -> PlanningTaskSummary {
        PlanningTaskSummary(id: id, title: "Pay rent", metadata: PlanningTaskMetadata(taskID: id))
    }
}
