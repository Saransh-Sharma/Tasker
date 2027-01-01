import Foundation
import LifeBoardDomain

/// Saves a changed day as one change with one Undo.
///
/// `MoveTaskUseCase.move` sends every task to the same place. Here each task has
/// its own, so this applies the same rule (`TaskMoveRule`) task by task, takes
/// the time blocks along the same way, and writes one receipt from the same
/// source. Undo is `MoveTaskUseCase.undo`.
struct FitPlanUseCase: Sendable {
    let moves: MoveTaskUseCase
    private let ledger: any PlanningMutationRepository

    init(moves: MoveTaskUseCase, ledger: any PlanningMutationRepository) {
        self.moves = moves
        self.ledger = ledger
    }

    /// Tasks finished in the meantime are left alone. `source` names the receipt
    /// of a caller that looks for its own, as a repair does.
    func apply(
        _ decisions: [FitDecision],
        source: String = MoveTaskUseCase.receiptSource,
        now: Date = Date(),
        recheck: (@Sendable () async throws -> Void)? = nil
    ) async throws -> MoveResult {
        let byID = Dictionary(decisions.map { ($0.taskID, $0) }, uniquingKeysWith: { _, last in last })
        let rule = TaskMoveRule(now: now, calendar: moves.calendar)
        var mutations: [PlanMutation] = []
        var changed: [FitDecision] = []
        var nextStart: Date?
        for task in try await moves.tasks(ids: decisions.map(\.taskID)) where task.isComplete == false {
            guard let decision = byID[task.id] else { continue }
            var destination = decision.destination
            if case .laterToday(let first) = destination {
                // One after another, as `MoveTaskUseCase.move` lays them.
                let start = nextStart ?? first
                destination = .laterToday(start: start)
                nextStart = start.addingTimeInterval(task.duration)
            }
            var changes = rule.mutations(moving: task, to: destination)
            if decision.resetsMoveCount {
                changes = ThirdMove.startingOver(changes, for: task, now: now)
            }
            guard changes.isEmpty == false else { continue }
            mutations += changes
            changed.append(decision)
        }
        guard changed.isEmpty == false else {
            try await recheck?()
            return .unchanged
        }

        let text = receiptText(for: changed, now: now)
        mutations += try await moves.blocksFollowing(mutations, now: now)
        // Check after reading the tasks and the blocks that would follow
        // them. A stale preview cannot prepare or apply a partial batch.
        try await recheck?()
        let receipt = try await ledger.prepare(.batch(mutations), source: source, summary: text)
        do {
            try await ledger.apply(receiptID: receipt.id)
        } catch {
            // A lost acknowledgement is recoverable only when this exact
            // operation is recorded as applied. Never send the batch twice.
            let committed = try? await ledger.fetchMutationReceipts(since: nil).contains {
                $0.id == receipt.id && $0.state == .applied && $0.receipt.forwardData == receipt.forwardData
            }
            guard committed == true else { throw error }
        }
        let taskIDs = changed.map(\.taskID)
        announce(taskIDs)
        return MoveResult(receiptID: receipt.id, receiptText: text, taskIDs: taskIDs)
    }

    /// When the current run of moves began, for the tasks that ask. A year of
    /// receipts is enough: the date is left out rather than guessed.
    func movedSince(_ taskIDs: Set<UUID>, now: Date = Date()) async throws -> [UUID: Date] {
        guard taskIDs.isEmpty == false else { return [:] }
        let start = moves.calendar.date(byAdding: .year, value: -1, to: now)
        return ThirdMove.startDates(for: taskIDs, in: try await ledger.fetchMutationReceipts(since: start))
    }

    /// Names the place when there is only one.
    private func receiptText(for decisions: [FitDecision], now: Date) -> String {
        let moved = decisions.filter { $0.destination != .today }
        guard let first = moved.first else {
            return MoveDestination.today.receiptText(count: decisions.count, now: now, calendar: moves.calendar)
        }
        let places = Set(moved.map { $0.destination.resolved(now: now, calendar: moves.calendar) })
        return places.count == 1
            ? first.destination.receiptText(count: moved.count, now: now, calendar: moves.calendar)
            : String(localized: "\(moved.count) tasks moved")
    }

    /// Home, reminders and widgets reload on this, as after any other move.
    private func announce(_ taskIDs: [UUID]) {
        let payload = HomeTaskMutationPayload(
            reason: taskIDs.count == 1 ? .rescheduled : .bulkChanged,
            source: "fitPlanUseCase",
            taskID: taskIDs.count == 1 ? taskIDs.first : nil
        )
        TaskNotificationDispatcher.postOnMain(name: .homeTaskMutation, userInfo: payload.userInfo)
    }
}
