import Foundation

/// A task about to be moved for the third time, and what to say about it.
struct ThirdMoveQuestion: Equatable, Identifiable, Sendable {
    let taskID: UUID
    /// Moves so far, without this one.
    let moveCount: Int
    let since: Date?

    var id: UUID { taskID }
}

/// The third move, for screens other than Make it fit.
extension FitPlanUseCase {
    /// Which of the tasks have to be asked about before they go to
    /// `destination`. Empty for a picked day, Someday and Let it go: choosing
    /// one of those is already an answer.
    func questions(moving taskIDs: [UUID], to destination: MoveDestination, now: Date = Date()) async throws -> [ThirdMoveQuestion] {
        guard destination.answersThirdMove == false, destination != .alreadyDone else { return [] }
        let rule = TaskMoveRule(now: now, calendar: moves.calendar)
        let asking = try await askingTasks(taskIDs).filter { task in
            // Already there: nothing moves, so nothing is counted.
            rule.mutations(moving: task, to: destination).isEmpty == false
        }
        return try await questions(about: asking, now: now)
    }

    /// The question for a task some other change is about to move.
    func question(moving taskID: UUID, now: Date = Date()) async throws -> ThirdMoveQuestion? {
        try await questions(about: try await askingTasks([taskID]), now: now).first
    }

    /// Moves every task to `destination`, except those with an answer of their
    /// own. One change, one Undo. An answered task starts its count over.
    func move(
        taskIDs: [UUID],
        to destination: MoveDestination,
        answers: [UUID: ThirdMoveChoice],
        now: Date = Date()
    ) async throws -> MoveResult {
        let asking = Set(try await askingTasks(taskIDs).map(\.id))
        return try await apply(taskIDs.map { id in
            if let answer = answers[id] {
                return FitDecision(taskID: id, destination: answer.destination, resetsMoveCount: true)
            }
            return FitDecision(
                taskID: id,
                destination: destination,
                resetsMoveCount: destination.answersThirdMove && asking.contains(id)
            )
        }, now: now)
    }

    func answer(
        _ choice: ThirdMoveChoice,
        taskID: UUID,
        source: String = MoveTaskUseCase.receiptSource,
        now: Date = Date()
    ) async throws -> MoveResult {
        try await apply(
            [FitDecision(taskID: taskID, destination: choice.destination, resetsMoveCount: true)], source: source, now: now
        )
    }

    private func askingTasks(_ taskIDs: [UUID]) async throws -> [MovableTask] {
        try await moves.tasks(ids: taskIDs).filter {
            $0.isComplete == false && ThirdMove.asks(moveCount: $0.state.moveCount)
        }
    }

    private func questions(about tasks: [MovableTask], now: Date) async throws -> [ThirdMoveQuestion] {
        let since = try await movedSince(Set(tasks.map(\.id)), now: now)
        return tasks.map { ThirdMoveQuestion(taskID: $0.id, moveCount: $0.state.moveCount, since: since[$0.id]) }
    }
}

private extension MoveDestination {
    var answersThirdMove: Bool {
        switch self {
        case .day, .someday, .letGo: true
        case .today, .laterToday, .tomorrow, .alreadyDone: false
        }
    }
}
