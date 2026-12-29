import Foundation
import LifeBoardUI

/// What a task that keeps moving can become. Any of them starts its count over.
enum ThirdMoveChoice: Equatable, Sendable {
    /// Stays today and starts a 10-minute focus session.
    case firstTenMinutes
    case day(Date)
    case someday
    case letGo

    static let focusDuration: TimeInterval = 10 * 60

    var destination: MoveDestination {
        switch self {
        case .firstTenMinutes: .today
        case .day(let date): .day(date)
        case .someday: .someday
        case .letGo: .letGo
        }
    }
}

/// The third move of a task asks instead of moving it.
enum ThirdMove {
    static let limit = 3

    /// `moveCount` is how often the task has moved so far, without this move.
    static func asks(moveCount: Int) -> Bool { moveCount + 1 >= limit }

    /// "Moved 3 times · since Dec 12". It counts the move being made. The date
    /// is left out when no receipt says when the moves began.
    static func fact(moveCount: Int, since: Date?, calendar: Calendar = .current) -> String {
        let moved = String(localized: "Moved \(moveCount + 1) times")
        guard let since else { return moved }
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.timeZone = calendar.timeZone
        return moved + RowFact.separator + String(localized: "since \(since.formatted(style))")
    }

    /// When each task's current run of moves began: the applied receipt that
    /// took its count from 0 to 1. Undone moves do not count, and a count that
    /// was started over hides everything before it.
    static func startDates(for ids: Set<UUID>, in records: [PlanningReceiptRecord]) -> [UUID: Date] {
        var open = ids
        var found: [UUID: Date] = [:]
        let decoder = JSONDecoder()
        let newestFirst = records.filter { $0.state == .applied }.sorted { $0.effectiveAt > $1.effectiveAt }
        for record in newestFirst {
            guard open.isEmpty == false else { break }
            guard let mutation = try? decoder.decode(PlanMutation.self, from: record.receipt.forwardData) else { continue }
            for change in moveStates(in: mutation) where open.contains(change.taskID) {
                if change.after < change.before {
                    open.remove(change.taskID)
                } else if change.before == 0, change.after > 0 {
                    found[change.taskID] = record.effectiveAt
                    open.remove(change.taskID)
                }
            }
        }
        return found
    }

    private static func moveStates(in mutation: PlanMutation) -> [(taskID: UUID, before: Int, after: Int)] {
        switch mutation {
        case let .setTaskMoveState(taskID, before, after):
            return [(taskID: taskID, before: before.moveCount, after: after.moveCount)]
        case let .batch(values):
            return values.flatMap { moveStates(in: $0) }
        default:
            return []
        }
    }

    /// `changes` with the task's move count set to 0 instead of one higher.
    static func startingOver(_ changes: [PlanMutation], for task: MovableTask, now: Date) -> [PlanMutation] {
        var isCounted = false
        var result = changes.map { change -> PlanMutation in
            guard case let .setTaskMoveState(taskID, before, after) = change else { return change }
            isCounted = true
            var state = after
            state.moveCount = 0
            return .setTaskMoveState(taskID: taskID, before: before, after: state)
        }
        guard isCounted == false, task.state.moveCount != 0 else { return result }
        if result.isEmpty {
            var planning = task.planning
            planning.updatedAt = now
            result.append(.saveTaskMetadata(before: task.planning, after: planning))
        }
        var state = task.state
        state.moveCount = 0
        result.append(.setTaskMoveState(taskID: task.id, before: task.state, after: state))
        return result
    }
}
