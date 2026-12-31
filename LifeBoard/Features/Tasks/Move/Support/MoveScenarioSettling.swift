import Foundation

/// A planning ledger that can also move tasks. Stores that write planning
/// changes of their own ask it, so none needs extra wiring to obey the rule.
protocol MoveTaskProviding: Sendable {
    var moveTasks: MoveTaskUseCase { get }
}

/// For screens that decide tasks in a batch of their own and must keep its one
/// receipt (Close the day, the week workspace, a repair). Their mutations plan
/// the days; this adds what each move means for the rest of the task, exactly
/// as `MoveTaskUseCase` would have written it.
extension MoveTaskUseCase {
    func settling(_ scenario: PlanningScenario, now: Date) async throws -> PlanningScenario {
        var settled = scenario
        settled.proposedMutations += try await consequences(
            of: scenario.proposedMutations, settlesInPlace: true, now: now
        )
        return settled
    }

    /// Deadlines, times, move counts and time blocks. A change that moves no
    /// task (a pin, a context, "waiting") has none, unless `settlesInPlace`.
    /// `keepsTimes` is for a caller that has just written the times the person
    /// chose: they stay exactly as they are, and only the rest settles.
    func consequences(
        of mutations: [PlanMutation],
        settlesInPlace: Bool = false,
        keepsTimes: Bool = false,
        now: Date = Date()
    ) async throws -> [PlanMutation] {
        let planned = Self.plannedChanges(in: mutations).filter { change in
            settlesInPlace
                || change.before.planningDay != change.after.planningDay
                || change.before.unscheduledDisposition != change.after.unscheduledDisposition
        }
        guard planned.isEmpty == false else { return [] }

        let movable: [MovableTask]
        do {
            movable = try await tasks(ids: planned.map(\.after.taskID))
        } catch PlanningPersistenceError.taskNotFound(_) {
            // Applying the change itself, or its version check, names the task.
            return []
        }
        let byID = Dictionary(movable.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rule = TaskMoveRule(now: now, calendar: calendar)
        let states = planned.compactMap { change -> PlanMutation? in
            guard let task = byID[change.after.taskID],
                  let state = rule.stateChange(of: task, from: change.before, to: change.after) else { return nil }
            guard keepsTimes, case .setTaskMoveState(let id, let before, var after) = state else { return state }
            after.scheduledStartAt = before.scheduledStartAt
            after.scheduledEndAt = before.scheduledEndAt
            after.isAllDay = before.isAllDay
            return .setTaskMoveState(taskID: id, before: before, after: after)
        }
        return states + (try await blocksFollowing(mutations, now: now))
    }

    private static func plannedChanges(
        in mutations: [PlanMutation]
    ) -> [(before: PlanningTaskMetadata, after: PlanningTaskMetadata)] {
        mutations.flatMap { mutation -> [(before: PlanningTaskMetadata, after: PlanningTaskMetadata)] in
            switch mutation {
            case let .saveTaskMetadata(before, after): [(before: before, after: after)]
            case let .batch(values): plannedChanges(in: values)
            default: []
            }
        }
    }
}

extension TaskMoveRule {
    /// The deadline, time and move count that go with a planning change made
    /// elsewhere; `nil` when nothing but the plan changes.
    func stateChange(
        of task: MovableTask,
        from before: PlanningTaskMetadata,
        to after: PlanningTaskMetadata
    ) -> PlanMutation? {
        let changes: [PlanMutation]
        if let day = after.planningDay?.startDate(calendar: calendar) {
            changes = mutations(moving: task, to: .day(day), settlesInPlace: true)
        } else {
            switch after.unscheduledDisposition {
            case .someday: changes = mutations(moving: task, to: .someday)
            case .archived: changes = mutations(moving: task, to: .letGo)
            case .reference: changes = mutations(performing: .unschedule, on: task)
            // Taken off its day. Brought back from Someday it was on none.
            case .inbox where before.planningDay != nil: changes = mutations(performing: .unschedule, on: task)
            case .inbox, .deleted: return nil
            }
        }
        return changes.first { mutation in
            if case .setTaskMoveState = mutation { return true }
            return false
        }
    }
}

extension PlanningTaskMetadata {
    /// Off every day. A "must do" or a pin would keep it on top of a list
    /// nobody plans from.
    func resting(as disposition: UnscheduledDisposition, now: Date = Date()) -> PlanningTaskMetadata {
        var rested = self
        rested.planningDay = nil
        rested.unscheduledDisposition = disposition
        rested.commitmentLevel = .standard
        rested.pinOrder = nil
        rested.updatedAt = now
        return rested
    }
}

extension TaskDefinition {
    /// The row as a move left it, for callers that hand a `TaskDefinition` back.
    func moved(to task: MovableTask) -> TaskDefinition {
        var row = self
        row.dueDate = task.state.dueDate
        row.scheduledStartAt = task.state.scheduledStartAt
        row.scheduledEndAt = task.state.scheduledEndAt
        row.isAllDay = task.state.isAllDay
        row.replanCount = task.state.moveCount
        row.updatedAt = task.planning.updatedAt
        return row
    }
}
