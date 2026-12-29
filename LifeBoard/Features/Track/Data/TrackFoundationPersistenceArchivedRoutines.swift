import Foundation

extension CoreDataTrackFoundationRepository {
    public func fetchRoutines() async throws -> [RoutineDefinition] {
        try await fetchRoutines(archived: false)
    }

    public func fetchArchivedRoutines() async throws -> [RoutineDefinition] {
        try await fetchRoutines(archived: true)
    }
}
