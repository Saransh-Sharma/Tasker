import CoreData
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// The real repositories over an in-memory store, as the project page has them.
@MainActor
final class ProjectOrganizeTestStore {
    let container: NSPersistentContainer
    let dependencies: PlanFeatureDependencies
    let organize: ProjectOrganizeUseCase
    let templates: ProjectTemplateUseCase
    let project = Project(name: "Launch")

    init() async throws {
        let container = NSPersistentContainer(name: "ProjectOrganizeTestStore", managedObjectModel: try PersistenceTestModel.model())
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { failure = $1 }
        if let failure { throw failure }
        self.container = container
        container.viewContext.automaticallyMergesChangesFromParent = true
        dependencies = PlanFeatureDependencies(
            planningRepository: CoreDataPlanningRepository(container: container),
            taskDefinitionRepository: CoreDataTaskDefinitionRepository(container: container),
            projectRepository: CoreDataProjectRepository(container: container),
            sectionRepository: CoreDataSectionRepository(container: container),
            tagRepository: CoreDataTagRepository(container: container),
            gamificationEngine: GamificationService(repository: CoreDataGamificationRepository(container: container)),
            taskTagLinkRepository: CoreDataTaskTagLinkRepository(container: container),
            taskDependencyRepository: CoreDataTaskDependencyRepository(container: container)
        )
        organize = ProjectOrganizeUseCase(
            sections: dependencies.sectionRepository.map { ManageSectionsUseCase(repository: $0) },
            tags: ManageTagsUseCase(repository: dependencies.tagRepository),
            tasks: dependencies.taskDefinitionRepository,
            tagLinks: dependencies.taskTagLinkRepository,
            planning: dependencies.planningRepository
        )
        templates = ProjectTemplateUseCase(
            projects: dependencies.projectRepository,
            sections: dependencies.sectionRepository,
            tasks: dependencies.taskDefinitionRepository,
            dependencyLinks: dependencies.taskDependencyRepository,
            planning: dependencies.planningRepository
        )
        let repository = dependencies.projectRepository
        let new = project
        let _: Project = try await repositoryValue { repository.createProject(new, completion: $0) }
    }

    @discardableResult
    func makeTask(
        _ title: String,
        section: UUID? = nil,
        parent: UUID? = nil,
        tags: [UUID] = [],
        minutes: Double? = nil,
        due: Date? = nil,
        isComplete: Bool = false
    ) async throws -> UUID {
        let repository = dependencies.taskDefinitionRepository
        let new = TaskDefinition(
            projectID: project.id, projectName: project.name, sectionID: section, parentTaskID: parent,
            title: title, details: "A note", dueDate: due, estimatedDuration: minutes.map { $0 * 60 }
        )
        let _: TaskDefinition = try await repositoryValue { repository.create(new, completion: $0) }
        if let links = dependencies.taskTagLinkRepository, tags.isEmpty == false {
            let _: Void = try await repositoryValue { links.replaceTagLinks(taskID: new.id, tagIDs: tags, completion: $0) }
        }
        if isComplete {
            let request = UpdateTaskDefinitionRequest(id: new.id, isComplete: true, dateCompleted: Date())
            let _: TaskDefinition = try await repositoryValue { repository.update(request: request, completion: $0) }
        }
        return new.id
    }

    func task(_ id: UUID) async throws -> TaskDefinition {
        let repository = dependencies.taskDefinitionRepository
        let found: TaskDefinition? = try await repositoryValue { repository.fetchTaskDefinition(id: id, completion: $0) }
        return try XCTUnwrap(found)
    }

    func tasks(in projectID: UUID) async throws -> [TaskDefinition] {
        let repository = dependencies.taskDefinitionRepository
        let all: [TaskDefinition] = try await repositoryValue { repository.fetchAll(completion: $0) }
        return all.filter { $0.projectID == projectID }
    }

    func setDisposition(_ disposition: UnscheduledDisposition, on id: UUID) async throws {
        try await dependencies.planningRepository.saveTaskMetadata(
            PlanningTaskMetadata(taskID: id, unscheduledDisposition: disposition)
        )
    }

    func sectionNames() async throws -> [String] {
        try await organize.organization(projectID: project.id).sections.map(\.name)
    }

    func tagNames() async throws -> [String] {
        try await organize.organization(projectID: project.id).tags.map(\.name)
    }
}
