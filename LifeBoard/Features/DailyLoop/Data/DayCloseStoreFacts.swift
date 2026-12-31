import Foundation

/// What became of the day's tasks.
struct DayCloseTaskFacts: Equatable {
    /// `nil` when the completions could not be read, which is not zero.
    var done: Int?
    var left = 0
    var moved = 0
}

extension DayCloseStore {
    /// Counted from the day itself: what was finished on it, what is still open
    /// on it and what left it. Tonight's choices count as soon as they are made,
    /// and the receipt says the same once the day is closed or reopened.
    var taskFacts: DayCloseTaskFacts {
        var done = Set((ribbon?.completionMarks ?? []).map(\.id))
        var moved: Set<UUID> = []
        if let appliedReceipt {
            // Marked done after midnight, a task still belongs to this day.
            done.formUnion(appliedReceipt.completedTaskIDs)
            moved = appliedReceipt.movedTaskIDs
        } else {
            for (id, direction) in decisions {
                if direction == .doneAnyway { done.insert(id) } else { moved.insert(id) }
            }
        }
        let left = unfinished.filter { done.contains($0.id) == false && moved.contains($0.id) == false }.count
        moved.formUnion(evening.movedEarlier)
        let isUnknown = ribbon?.summary.completedCount == nil && done.isEmpty
        return DayCloseTaskFacts(done: isUnknown ? nil : done.count, left: left, moved: moved.subtracting(done).count)
    }

    /// "Close the day", or "Close Tuesday" once that day is over.
    var closeTitle: String {
        guard let start = day.startDate(calendar: calendar) else { return String(localized: "Close the day") }
        return RitualWindow.closeTitle(for: start, now: HomeReferenceClock.now, calendar: calendar)
    }

    /// Moves made during the day, from Home, Plan or a third move's answer.
    /// One that came back is open again, so it is not in here.
    func readMovedEarlier() async -> Set<UUID> {
        guard let start = day.startDate(calendar: calendar) else { return [] }
        let records = (try? await reader.fetchMutationReceipts(since: start)) ?? []
        let earlier = records.filter { $0.state == .applied && $0.receipt.source != receiptSource }
        return earlier
            .reduce(into: Set<UUID>()) { $0.formUnion($1.receipt.taskIDsMoved(off: day, calendar: calendar)) }
            .subtracting(unfinished.map(\.id))
    }
}

extension PlanMutationReceipt {
    var completedTaskIDs: Set<UUID> {
        Set(steps.compactMap { step in
            guard case .setTaskCompletion(let id, _, true) = step else { return nil }
            return id
        })
    }

    /// The tasks `movedTaskCount` counts.
    var movedTaskIDs: Set<UUID> {
        Set(steps.compactMap { step in
            guard case .saveTaskMetadata(let before, let after) = step,
                  before.planningDay != after.planningDay
                    || before.unscheduledDisposition != after.unscheduledDisposition else { return nil }
            return after.taskID
        })
    }

    /// Tasks that were on `day`, by plan or else by deadline, and are not now.
    func taskIDsMoved(off day: PlanningDay, calendar: Calendar) -> Set<UUID> {
        let steps = self.steps
        var dueBefore: [UUID: Date] = [:]
        for case .setTaskMoveState(let id, let before, _) in steps { dueBefore[id] = before.dueDate }
        let start = day.startDate(calendar: calendar)
        return Set(steps.compactMap { step in
            guard case .saveTaskMetadata(let before, let after) = step,
                  after.unscheduledDisposition != .deleted,
                  after.planningDay?.isSameDay(as: day) != true else { return nil }
            let wasHere: Bool
            if let planned = before.planningDay {
                wasHere = planned.isSameDay(as: day)
            } else if let start, let due = dueBefore[after.taskID] {
                wasHere = calendar.isDate(due, inSameDayAs: start) && before != after
            } else {
                wasHere = false
            }
            return wasHere ? after.taskID : nil
        })
    }

    private var steps: [PlanMutation] {
        guard let mutation = try? JSONDecoder().decode(PlanMutation.self, from: forwardData) else { return [] }
        return Self.steps(of: mutation)
    }

    private static func steps(of mutation: PlanMutation) -> [PlanMutation] {
        guard case .batch(let children) = mutation else { return [mutation] }
        return children.flatMap { steps(of: $0) }
    }
}
