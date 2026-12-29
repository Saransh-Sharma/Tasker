import Foundation

/// What Make it fit and the third move need, so they can open over Home as well
/// as Plan. The shell injects it, because files under Features/ may not reach
/// for the composition root.
struct MakeItFitCapability: Sendable {
    let plan: FitPlanUseCase
    let load: @Sendable (_ now: Date) async throws -> FitDay
    /// Saves how long a task takes.
    let setEstimate: @Sendable (_ taskID: UUID, _ duration: TimeInterval) async throws -> Void
    /// Names for the tasks a third move asks about.
    let titles: @Sendable (_ taskIDs: Set<UUID>) async throws -> [UUID: String]
}
