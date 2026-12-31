import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Tomorrow asks instead of moving a task for the third time.
@MainActor
final class DayCloseThirdMoveTests: XCTestCase {
    private var store: MoveTestStore!

    override func setUp() async throws {
        store = try MoveTestStore()
    }

    /// Moved to tomorrow and back, so the next move is the third.
    private func makeTwiceMovedTask() async throws -> UUID {
        let id = try await store.makeTask(planned: 0, due: nil)
        _ = try await store.moves.move(taskIDs: [id], to: .tomorrow)
        _ = try await store.moves.move(taskIDs: [id], to: .today)
        let task = try await store.stored(id)
        XCTAssertEqual(task.state.moveCount, 2)
        return id
    }

    private func makeScreen() async throws -> DayCloseStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "DayCloseThirdMoveTests.\(UUID().uuidString)"))
        let screen = DayCloseStore(
            reader: store.planning,
            scenarios: DefaultPlanningScenarioCoordinator(planning: store.planning, mutations: store.planning),
            day: PlanningDay(date: Date()),
            closureLog: DayLoopClosureLog(defaults: defaults)
        )
        screen.moveTasks = store.moves
        screen.evening.thirdMove = FitPlanUseCase(moves: store.moves, ledger: store.planning)
        await screen.load()
        return screen
    }

    func testAThirdMoveToTomorrowAsksInstead() async throws {
        let id = try await makeTwiceMovedTask()
        let screen = try await makeScreen()

        screen.decide(.tomorrow, for: id)

        XCTAssertTrue(screen.isAskingThirdMove(id))
        XCTAssertNil(screen.decisions[id])
        XCTAssertTrue(screen.anchorCandidates.isEmpty, "First tomorrow would move it too")
        screen.decide(.doneAnyway, for: id)
        XCTAssertEqual(screen.decisions[id], .doneAnyway)
    }

    func testAllToTomorrowLeavesThirdMovesOnTheDeck() async throws {
        let asking = try await makeTwiceMovedTask()
        let fresh = [try await store.makeTask(planned: 0, due: nil), try await store.makeTask(planned: 0, due: nil)]
        let screen = try await makeScreen()

        screen.moveAllToTomorrow()

        XCTAssertEqual(Set(screen.decisions.keys), Set(fresh))
        XCTAssertEqual(screen.remainingCards.map(\.id), [asking])
        XCTAssertTrue(screen.isAskingThirdMove(asking))
    }

    func testAnAnswerStartsTheCountOverAndCanBeUndone() async throws {
        let id = try await makeTwiceMovedTask()
        let screen = try await makeScreen()
        screen.decide(.tomorrow, for: id)

        let result = try await screen.answerThirdMove(.day(store.day(3)), for: id)

        let moved = try await store.stored(id)
        XCTAssertEqual(moved.state.moveCount, 0)
        XCTAssertEqual(moved.planning.planningDay?.startDate(), store.day(3))
        XCTAssertTrue(screen.unfinished.isEmpty)

        try await screen.undoThirdMove(result)
        XCTAssertEqual(screen.unfinished.map(\.id), [id])
        XCTAssertFalse(screen.isAskingThirdMove(id))
    }
}
