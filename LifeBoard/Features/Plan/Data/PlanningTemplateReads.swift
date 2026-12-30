import Foundation

extension CoreDataPlanningRepository {
    /// Every task but those inside a project template.
    public func fetchPlanningTasks(includeCompleted: Bool) async throws -> [PlanningTaskSummary] {
        try await fetchPlanningTasks(includeCompleted: includeCompleted, inTemplate: nil)
    }

    /// What a template holds, for the template’s own page.
    public func fetchTemplateTasks(projectID: UUID) async throws -> [PlanningTaskSummary] {
        try await fetchPlanningTasks(includeCompleted: true, inTemplate: projectID)
    }
}
