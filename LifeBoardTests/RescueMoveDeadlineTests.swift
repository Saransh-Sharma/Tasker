import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// The deck only offers tasks long past their deadline, but a card can be out
/// of date: the deadline may have been changed elsewhere since it was dealt.
@MainActor
final class RescueMoveDeadlineTests: XCTestCase {
    private var store: MoveTestStore!
    private var scope: OverdueRescueSessionScope!

    override func setUp() async throws {
        store = try MoveTestStore()
        scope = OverdueRescueSessionScope(accountScopeID: "rescue-move-\(UUID().uuidString)", workspaceID: nil, rescueDay: Date())
    }

    override func tearDown() async throws {
        UserDefaultsOverdueRescueSessionStore().clearSync(scope: scope)
    }

    func testRescueKeepMovesAnArrivedDeadline() async throws {
        let id = try await store.makeTask(planned: -20, due: store.day(-20))
        let before = try await store.stored(id)
        let deck = makeDeck([try await store.definition(id)])

        deck.keepToday(source: .tap)
        await wait { deck.state == .completed }
        let kept = try await store.stored(id)
        XCTAssertEqual(kept.state.dueDate, store.day(0))
        XCTAssertEqual(kept.planning.planningDay?.startDate(), store.day(0))
        let receipts = try await store.appliedReceipts()
        XCTAssertEqual(receipts.count, 1)

        deck.undoLast()
        await wait { deck.state == .active }
        let restored = try await store.stored(id)
        XCTAssertEqual(restored, before)
    }

    /// Already planned for today, still 20 days late: Keep has to settle it, or
    /// the same card is dealt again tomorrow.
    func testRescueKeepSettlesATaskAlreadyOnToday() async throws {
        let id = try await store.makeTask(planned: 0, due: store.day(-20))
        let deck = makeDeck([try await store.definition(id)])
        deck.keepToday(source: .tap)
        await wait { deck.state == .completed }
        let kept = try await store.stored(id)
        XCTAssertEqual(kept.state.dueDate, store.day(0))
        XCTAssertEqual(kept.state.moveCount, 0)
    }

    func testRescueKeepKeepsAFutureDeadline() async throws {
        let id = try await store.makeTask(planned: -20, due: store.day(5))
        let deck = makeDeck([try await staleCard(id)])
        deck.keepToday(source: .tap)
        await wait { deck.state == .completed }
        let kept = try await store.stored(id)
        XCTAssertEqual(kept.state.dueDate, store.day(5))
        XCTAssertEqual(kept.planning.planningDay?.startDate(), store.day(0))
    }

    func testRescueMoveLaterKeepsAFutureDeadline() async throws {
        let id = try await store.makeTask(planned: -20, due: store.day(9))
        let deck = makeDeck([try await staleCard(id)])
        deck.moveLater(source: .tap)
        await wait { deck.state == .completed }
        let moved = try await store.stored(id)
        XCTAssertEqual(moved.state.dueDate, store.day(9))
        XCTAssertGreaterThan(try XCTUnwrap(moved.planning.planningDay?.startDate()), store.day(0))
    }

    func testRescueMoveLaterMovesAnArrivedDeadline() async throws {
        let id = try await store.makeTask(planned: nil, due: store.day(-20))
        let deck = makeDeck([try await store.definition(id)])
        deck.moveLater(source: .tap)
        await wait { deck.state == .completed }
        let moved = try await store.stored(id)
        XCTAssertEqual(moved.state.dueDate, moved.planning.planningDay?.startDate())
        XCTAssertGreaterThan(try XCTUnwrap(moved.state.dueDate), store.day(0))
    }

    func testRescueBulkKeepsAFutureDeadline() async throws {
        let id = try await store.makeTask(planned: -20, due: store.day(5))
        let card = try await staleCard(id)
        _ = try await store.run(proposal([card], [EvaBatchMutationInstruction(taskID: id, dueDate: store.day(1))]))
        let moved = try await store.stored(id)
        XCTAssertEqual(moved.state.dueDate, store.day(5))
        XCTAssertEqual(moved.planning.planningDay?.startDate(), store.day(1))
    }

    func testRescueBulkMovesAnArrivedDeadline() async throws {
        let kept = try await store.makeTask(planned: -20, due: store.day(-20))
        let filed = try await store.makeTask(planned: -20, due: store.day(-20))
        let before = [try await store.stored(kept), try await store.stored(filed)]
        let run = try await store.run(proposal(
            [try await store.definition(kept), try await store.definition(filed)],
            [
                EvaBatchMutationInstruction(taskID: kept, dueDate: store.day(0)),
                EvaBatchMutationInstruction(taskID: filed, projectID: ProjectConstants.inboxProjectID, clearDueDate: true)
            ]
        ))
        let moved = [try await store.stored(kept), try await store.stored(filed)]
        XCTAssertEqual(moved.map(\.state.dueDate), [store.day(0), nil])

        try await store.undoRun(run)
        let after = [try await store.stored(kept), try await store.stored(filed)]
        XCTAssertEqual(after.map(\.state), before.map(\.state))
        XCTAssertEqual(after.map(\.planning.planningDay), before.map(\.planning.planningDay))
    }

    /// The row as it was when the card was dealt: 20 days late.
    private func staleCard(_ id: UUID) async throws -> TaskDefinition {
        var task = try await store.definition(id)
        task.dueDate = store.day(-20)
        return task
    }

    private func proposal(_ tasks: [TaskDefinition], _ mutations: [EvaBatchMutationInstruction]) -> [AssistantCommand] {
        BuildEvaBatchProposalUseCase().execute(
            source: .rescue,
            tasksByID: Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) }),
            mutations: mutations
        ).envelope.commands
    }

    private func makeDeck(_ tasks: [TaskDefinition]) -> OverdueRescueViewModel {
        OverdueRescueViewModel(
            plan: nil,
            tasksByID: Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) }),
            projectsByID: [:],
            sessionScope: scope,
            onUpdate: { _, completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onDelete: { _, completion in completion(.success(())) },
            onRestore: { task, completion in completion(.success(task)) },
            onApplyBulk: { _, completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onUndoBulk: { completion in completion(.failure(NSError(domain: "test", code: 1))) },
            moves: store.moves,
            onTrack: { _, _ in }
        )
    }

    private func wait(_ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(3)
        while condition() == false {
            guard Date() < deadline else { return XCTFail("Timed out") }
            try? await _Concurrency.Task.sleep(nanoseconds: 2_000_000)
        }
    }
}
