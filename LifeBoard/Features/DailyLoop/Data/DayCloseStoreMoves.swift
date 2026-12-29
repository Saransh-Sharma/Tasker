import Foundation

extension DayCloseStore {
    /// The same scenario with each task's deadline, time, move count and time
    /// blocks settled, still one batch behind one day-stamped receipt.
    func settled(_ scenario: PlanningScenario, now: Date) async throws -> PlanningScenario {
        var result = scenario.source == .dayOpen ? releasingUnpicked(scenario, now: now) : scenario
        if let moveTasks { result = try await moveTasks.settling(result, now: now) }
        switch result.source {
        case .dayClose:
            if let anchorTaskID, let anchorStart, let task = unfinished.first(where: { $0.id == anchorTaskID }) {
                result.proposedMutations = DayCloseFirstTomorrow.placing(
                    task, at: anchorStart, in: result.proposedMutations, now: now
                )
            }
        case .dayOpen:
            result.proposedMutations = keepingMoveCounts(result.proposedMutations)
        default:
            break
        }
        return result
    }

    /// A task that was must-do, was offered as one and was turned off is no
    /// longer must-do. One the screen never picked is left as it was.
    private func releasingUnpicked(_ scenario: PlanningScenario, now: Date) -> PlanningScenario {
        guard openProposalWasEdited else { return scenario }
        let offered = pickedInAdvance.map(\.task)
        var result = scenario
        for task in offered where task.metadata.commitmentLevel == .mustDo && openSelection.contains(task.id) == false {
            var after = task.metadata
            after.commitmentLevel = .standard
            after.pinOrder = nil
            after.updatedAt = now
            result.proposedMutations.append(.saveTaskMetadata(before: task.metadata, after: after))
            result.touchedRecords.append(
                PlanningTouchedRecord(kind: "task", recordID: task.id, version: task.metadata.updatedAt)
            )
        }
        return result
    }

    /// Picking a task that was already due today plans it for today; it has not
    /// been put off, so its move count stays.
    private func keepingMoveCounts(_ mutations: [PlanMutation]) -> [PlanMutation] {
        let alreadyToday = Set(unfinished.map(\.id))
        return mutations.compactMap { mutation -> PlanMutation? in
            guard case .setTaskMoveState(let id, let before, var after) = mutation,
                  alreadyToday.contains(id) else { return mutation }
            after.moveCount = before.moveCount
            return before == after ? nil : .setTaskMoveState(taskID: id, before: before, after: after)
        }
    }
}
