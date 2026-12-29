import Foundation

/// Keeps the one task that matters most today and sends the rest to tomorrow.
///
/// It never adds a task. The older "lighter day" (`MinimumViableDayScenarioBuilder`)
/// pulls care, an outcome and a rest into the day, which makes a full day fuller.
enum KeepOneScenarioBuilder {
    struct Plan: Equatable, Sendable {
        let keptID: UUID
        let decisions: [FitDecision]
    }

    /// `nil` when there is nothing to choose between.
    static func make(from tasks: [PlanningTaskSummary]) -> Plan? {
        let ranked = ranked(tasks)
        guard let kept = ranked.first, ranked.count > 1 else { return nil }
        return Plan(
            keptID: kept.id,
            decisions: ranked.dropFirst().map { FitDecision(taskID: $0.id, destination: .tomorrow) }
        )
    }

    /// Most important first: can be started, must do, pinned, priority, the
    /// earliest deadline, the shortest, then the title so the order holds still.
    static func ranked(_ tasks: [PlanningTaskSummary]) -> [PlanningTaskSummary] {
        tasks.sorted { lhs, rhs in
            let left = rank(lhs), right = rank(rhs)
            if left != right { return left.lexicographicallyPrecedes(right) }
            if lhs.title != rhs.title { return lhs.title < rhs.title }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private static func rank(_ task: PlanningTaskSummary) -> [Double] {
        [
            task.dependenciesReady ? 0 : 1,
            task.metadata.commitmentLevel == .mustDo ? 0 : 1,
            Double(task.metadata.pinOrder ?? Int(Int32.max)),
            priority(task.priority),
            (task.dueDate ?? .distantFuture).timeIntervalSinceReferenceDate,
            task.estimatedDuration ?? .greatestFiniteMagnitude
        ]
    }

    private static func priority(_ band: FocusPriorityBand) -> Double {
        switch band {
        case .urgent: 0
        case .high: 1
        case .medium: 2
        case .low: 3
        }
    }
}
