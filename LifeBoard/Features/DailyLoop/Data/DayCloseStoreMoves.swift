import Foundation

extension DayCloseStore {
    /// The same scenario with each task's deadline, time, move count and time
    /// blocks settled, still one batch behind one day-stamped receipt.
    func settled(_ scenario: PlanningScenario, now: Date) async throws -> PlanningScenario {
        guard let moveTasks else { return scenario }
        return try await moveTasks.settling(scenario, now: now)
    }
}
