import Foundation

/// Reads the day a task is planned for. `TaskDefinition` does not carry it.
public protocol TaskPlannedDayReading: Sendable {
    func plannedDays(taskIDs: Set<UUID>, completion: @escaping @Sendable (Result<[UUID: Date], Error>) -> Void)
}
