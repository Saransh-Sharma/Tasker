import Foundation

/// Start the day's list: what it holds, and in which order.
extension DayCloseStore {
    /// Today's open tasks with the first few picked. Once the person has
    /// changed the list, their order and picks are kept across a reload.
    func refreshOpenProposal() {
        let candidates = DayOpenScenarioBuilder.candidates(
            tasks: unfinished, anchorTaskID: carriedAnchorTaskID, day: day, calendar: calendar
        )
        guard openProposalWasEdited else {
            openProposal = candidates
            openSelection = Set(pickedInAdvance.map(\.id))
            return
        }
        let open = Dictionary((unfinished + earlier).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var kept: [DayOpenCandidate] = []
        for candidate in openProposal {
            guard let task = open[candidate.id] else { continue }
            kept.append(DayOpenCandidate(task: task, origin: candidate.origin))
        }
        let listed = Set(kept.map(\.id))
        openProposal = kept + candidates.filter { listed.contains($0.id) == false }
        openSelection.formIntersection(openProposal.map(\.id))
        earlier.removeAll { listed.contains($0.id) }
    }

    var pickedInAdvance: [DayOpenCandidate] {
        DayOpenScenarioBuilder.proposal(
            tasks: unfinished, anchorTaskID: carriedAnchorTaskID, day: day,
            limit: startDayPicks(), calendar: calendar
        )
    }

    /// Brings a task from an earlier day onto today's list, picked.
    func pickEarlier(_ taskID: UUID) {
        guard let index = earlier.firstIndex(where: { $0.id == taskID }) else { return }
        openProposal.append(DayOpenCandidate(task: earlier.remove(at: index), origin: .standing))
        openSelection.insert(taskID)
        openProposalWasEdited = true
    }

    /// Puts one task where another is; the rest close up around it.
    func moveOpenCandidate(_ taskID: UUID, to targetID: UUID) {
        guard taskID != targetID,
              let from = openProposal.firstIndex(where: { $0.id == taskID }),
              let to = openProposal.firstIndex(where: { $0.id == targetID }) else { return }
        openProposal.insert(openProposal.remove(at: from), at: to)
        openProposalWasEdited = true
    }

    /// The same move for VoiceOver, one place at a time.
    func moveOpenCandidate(_ taskID: UUID, by offset: Int) {
        guard let from = openProposal.firstIndex(where: { $0.id == taskID }),
              openProposal.indices.contains(from + offset) else { return }
        moveOpenCandidate(taskID, to: openProposal[from + offset].id)
    }

    /// Yesterday's own tasks that are still open; a part of `earlier`.
    var openFromYesterday: [PlanningTaskSummary] {
        guard let yesterday = retrospectiveDay.startDate(calendar: calendar) else { return [] }
        return TodaysOpenTasks.all(in: earlier, on: yesterday, calendar: calendar)
    }

    var openReceiptText: String {
        if startedAutomatically { return String(localized: "Day started automatically") }
        let count = openReceipt?.plannedTaskCount ?? 0
        switch count {
        case 0: return String(localized: "Day started")
        case 1: return String(localized: "Day started · 1 task")
        default: return String(localized: "Day started · \(count) tasks")
        }
    }
}

extension PlanMutationReceipt {
    private var planChanges: [(before: PlanningTaskMetadata, after: PlanningTaskMetadata)] {
        guard let mutation = try? JSONDecoder().decode(PlanMutation.self, from: forwardData) else { return [] }
        return Self.planChanges(in: mutation)
    }

    private static func planChanges(
        in mutation: PlanMutation
    ) -> [(before: PlanningTaskMetadata, after: PlanningTaskMetadata)] {
        switch mutation {
        case .batch(let children): children.flatMap { planChanges(in: $0) }
        case .saveTaskMetadata(let before, let after): [(before: before, after: after)]
        default: []
        }
    }

    /// Tasks the day was started with. Read from the receipt, so it is right
    /// after a relaunch too.
    var plannedTaskCount: Int { plannedTaskIDs.count }

    var plannedTaskIDs: Set<UUID> {
        Set(planChanges.compactMap { $0.after.commitmentLevel == .mustDo ? $0.after.taskID : nil })
    }

    /// Tasks that left the day: to another day, to Someday, or let go.
    var movedTaskCount: Int {
        planChanges.count {
            $0.before.planningDay != $0.after.planningDay
                || $0.before.unscheduledDisposition != $0.after.unscheduledDisposition
        }
    }
}
