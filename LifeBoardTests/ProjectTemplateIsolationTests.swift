import CoreData
import XCTest
@testable import LifeBoard

/// A template's tasks are kept to be copied. They appear in the template only.
@MainActor
final class ProjectTemplateIsolationTests: XCTestCase {
    private var store: ProjectOrganizeTestStore!
    private var sourceID: UUID!
    private var template: ProjectTemplateRecord!

    override func setUp() async throws {
        store = try await ProjectOrganizeTestStore()
        sourceID = try await store.makeTask("Sketch", minutes: 45)
        template = try await store.templates.save(projectID: store.project.id)
    }

    func testPlanBacklogAndNowNeverSeeThem() async throws {
        let planning = store.dependencies.planningRepository
        let open = try await planning.fetchOpenPlanningTasks()
        XCTAssertEqual(open.map(\.id), [sourceID], "The pool Home's Now, Plan and the widgets choose from")
        let every = try await planning.fetchPlanningTasks(includeCompleted: true)
        let groups = PlanBacklogGrouping.groups(every, now: Date(), calendar: .current)
        XCTAssertEqual(groups[.archived] ?? [], [])
        let all = try await store.dependencies.taskExecutionProjection.tasks(for: TaskExecutionQuery(scope: .all, sort: .recentlyUpdated))
        XCTAssertEqual(all.map(\.id), [sourceID])
    }

    /// Search, Home, the task widgets and Eva all read tasks through this.
    func testSearchAndTheReadModelNeverSeeThem() async throws {
        let readModel = CoreDataTaskReadModelRepository(container: store.container)
        let found: TaskDefinitionSliceResult = try await repositoryValue {
            readModel.searchTasks(query: TaskSearchQuery(text: "sketch", includeCompleted: true, needsTotalCount: true, limit: 50, offset: 0), completion: $0)
        }
        XCTAssertEqual(found.tasks.map(\.id), [sourceID])
        XCTAssertEqual(found.totalCount, 1)
        let listed: TaskDefinitionSliceResult = try await repositoryValue {
            readModel.fetchTasks(query: TaskReadQuery(includeCompleted: true, limit: 50, offset: 0), completion: $0)
        }
        XCTAssertEqual(listed.tasks.map(\.id), [sourceID])
    }

    func testATaskWithNoProjectStaysInPlan() async throws {
        let context = store.container.newBackgroundContext()
        let id = try XCTUnwrap(sourceID)
        try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(entityName: "TaskDefinition")
            request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
            try context.fetch(request).first?.setValue(nil, forKey: "projectID")
            try context.save()
        }
        let open = try await store.dependencies.planningRepository.fetchOpenPlanningTasks()
        XCTAssertEqual(open.map(\.id), [id])
    }

    func testAnExportFilesThemUnderTheTemplate() async throws {
        let context = store.container.newBackgroundContext()
        let lists = try await context.perform {
            let reader = ExportRecordReader(context: context)
            let ids = { (kind: ExportKind, name: String) throws -> [UUID] in
                guard let section = kind.sections.first(where: { $0.name == name }) else { return [] }
                return try reader.objects(section).compactMap { $0.value(forKey: "id") as? UUID }
            }
            return (tasks: try ids(.tasks, "tasks"), inTemplates: try ids(.projects, "templateTasks"), count: try reader.inventory().tasks)
        }
        XCTAssertEqual(lists.tasks, [sourceID])
        XCTAssertEqual(lists.inTemplates, template.tasks.map(\.id))
        XCTAssertEqual(lists.count, 1)
    }

    func testOpeningTheTemplateShowsThem() async throws {
        let page = try await store.dependencies.taskExecutionProjection.projectSnapshot(projectID: template.project.id, completedTaskCount: 0)
        XCTAssertEqual(page?.tasks.map(\.id), template.tasks.map(\.id))
        let project = try await store.dependencies.taskExecutionProjection.projectSnapshot(projectID: store.project.id, completedTaskCount: 0)
        XCTAssertEqual(project?.tasks.map(\.id), [sourceID])
    }

    func testNewFromTemplateStillCopiesThemIntoPlan() async throws {
        let made = try await store.dependencies.projectTemplateInstantiationService
            .instantiate(sourceProjectID: template.project.id, name: "Launch 2")
        XCTAssertEqual(made.createdTasks.map(\.title), ["Sketch"])
        let open = try await store.dependencies.planningRepository.fetchOpenPlanningTasks()
        XCTAssertEqual(Set(open.map(\.id)), Set([sourceID] + made.createdTasks.map(\.id)))
    }

    /// Archiving a project made from a template must not hide the person's work.
    func testAnArchivedProjectMadeFromATemplateKeepsItsTasksInPlan() async throws {
        let made = try await store.dependencies.projectTemplateInstantiationService
            .instantiate(sourceProjectID: template.project.id, name: "Launch 2")
        var archived = made.createdProject
        archived.isArchived = true
        let projects = store.dependencies.projectRepository
        let request = archived
        let _: Project = try await repositoryValue { projects.updateProject(request, completion: $0) }
        let open = try await store.dependencies.planningRepository.fetchOpenPlanningTasks()
        XCTAssertTrue(Set(made.createdTasks.map(\.id)).isSubset(of: open.map(\.id)))
    }
}
