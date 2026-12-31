import XCTest
@testable import LifeBoard

/// "Save as template" on a project, then a new project from it.
@MainActor
final class ProjectTemplateRoundTripTests: XCTestCase {
    private var store: ProjectOrganizeTestStore!

    override func setUp() async throws { store = try await ProjectOrganizeTestStore() }

    func testATemplateRoundTripKeepsSectionsAndOpenTasksWithoutDates() async throws {
        let design = try await store.organize.createSection(named: "Design", projectID: store.project.id)
        let sketch = try await store.makeTask("Sketch", section: design.id, minutes: 45, due: Date())
        try await store.makeTask("Pick colors", section: design.id, parent: sketch)
        try await store.makeTask("Budget", minutes: 30)
        try await store.makeTask("Research", isComplete: true)
        let deleted = try await store.makeTask("Mistake")
        try await store.setDisposition(.deleted, on: deleted)

        let saved = try await store.templates.save(projectID: store.project.id)
        XCTAssertEqual(saved.project.name, "Launch Template")
        let templates = try await store.templates.templates()
        XCTAssertEqual(templates, [.init(id: saved.project.id, name: "Launch Template", taskCount: 3)])
        for task in try await store.tasks(in: saved.project.id) {
            XCTAssertNil(task.dueDate)
            XCTAssertNil(task.scheduledStartAt)
            XCTAssertNil(task.alertReminderTime)
            XCTAssertNil(task.repeatPattern)
            XCTAssertNil(task.details, "Notes stay with the project")
        }

        let service = store.dependencies.projectTemplateInstantiationService
        let offered = try await service.templates().map(\.id)
        XCTAssertEqual(offered, [saved.project.id])
        let made = try await service.instantiate(sourceProjectID: saved.project.id, name: "Launch 2").createdProject
        let sections = try await store.organize.organization(projectID: made.id).sections
        XCTAssertEqual(sections.map(\.name), ["Design"])
        let tasks = try await store.tasks(in: made.id)
        XCTAssertEqual(Set(tasks.map(\.title)), ["Sketch", "Pick colors", "Budget"])
        let newSketch = try XCTUnwrap(tasks.first { $0.title == "Sketch" })
        XCTAssertEqual(newSketch.estimatedDuration, 45 * 60)
        XCTAssertEqual(newSketch.sectionID, sections.first?.id)
        XCTAssertNil(newSketch.dueDate)
        XCTAssertEqual(tasks.first { $0.title == "Pick colors" }?.parentTaskID, newSketch.id)

        // The copies in the template are not work to do; the new project's are.
        let planned = try await store.dependencies.planningRepository.fetchTaskMetadata(taskIDs: Set((saved.tasks + tasks).map(\.id)))
        let dispositions = Dictionary(uniqueKeysWithValues: planned.map { ($0.taskID, $0.unscheduledDisposition) })
        for task in saved.tasks { XCTAssertEqual(dispositions[task.id], .archived) }
        XCTAssertEqual(dispositions[newSketch.id] ?? .inbox, .inbox)
    }

    func testUndoingASaveLeavesTheProjectAsItWas() async throws {
        let id = try await store.makeTask("Sketch")
        let saved = try await store.templates.save(projectID: store.project.id)
        try await store.templates.discard(saved)
        let templates = try await store.templates.templates()
        XCTAssertEqual(templates, [])
        let copies = try await store.tasks(in: saved.project.id)
        XCTAssertEqual(copies, [])
        let inbox = try await store.tasks(in: ProjectConstants.inboxProjectID)
        XCTAssertEqual(inbox, [], "No copy may fall into Inbox")
        let original = try await store.task(id)
        XCTAssertEqual(original.projectID, store.project.id)
    }

    func testATemplateIsRenamedDeletedAndPutBack() async throws {
        try await store.makeTask("Sketch", minutes: 45)
        let id = try await store.templates.save(projectID: store.project.id).project.id
        try await store.templates.rename(id, to: "Any launch")
        var templates = try await store.templates.templates()
        XCTAssertEqual(templates.map(\.name), ["Any launch"])

        let deletion = try await store.templates.delete(id)
        templates = try await store.templates.templates()
        XCTAssertEqual(templates, [])

        try await store.templates.restore(deletion)
        templates = try await store.templates.templates()
        XCTAssertEqual(templates, [.init(id: id, name: "Any launch", taskCount: 1)])
        let tasks = try await store.tasks(in: id)
        XCTAssertEqual(tasks.first?.estimatedDuration, 45 * 60)
    }

    func testAnArchivedProjectMadeFromATemplateIsNotATemplate() async throws {
        let template = try await store.templates.save(projectID: store.project.id).project
        var made = Project(name: "Real work", isArchived: true, templateId: template.id)
        XCTAssertFalse(ProjectTemplateUseCase.isTemplate(made))
        made.isArchived = false
        XCTAssertFalse(ProjectTemplateUseCase.isTemplate(made))
        XCTAssertTrue(ProjectTemplateUseCase.isTemplate(template))
    }

    func testProjectTemplateRetryPreservesCompletedStepAndLinkedTask() async throws {
        let first = try await store.makeTask("Sketch")
        let initial = try await store.templates.save(projectID: store.project.id)
        let copy = try await store.dependencies.projectTemplateInstantiationService.instantiate(
            sourceProjectID: initial.project.id, name: "Launch copy"
        )
        let projectID = copy.createdProject.id
        let kept = try XCTUnwrap(copy.createdTasks.first)
        let tasks = store.dependencies.taskDefinitionRepository
        let finish = UpdateTaskDefinitionRequest(id: kept.id, isComplete: true, dateCompleted: Date())
        let _: TaskDefinition = try await repositoryValue { tasks.update(request: finish, completion: $0) }
        try await store.makeTask("Review", parent: first)
        let next = try await store.templates.save(projectID: store.project.id)
        let changes = try await store.templates.previewChanges(templateID: next.project.id, projectID: projectID)
        XCTAssertEqual(changes.additions.map(\.title), ["Review"])
        let before = try await store.tasks(in: projectID)
        XCTAssertEqual(before.map(\.id), [kept.id])
        try await store.templates.applyChanges(changes)
        try await store.templates.applyChanges(changes)
        let saved = try await store.tasks(in: projectID)
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.first(where: { $0.id == kept.id })?.isComplete, true)
        XCTAssertEqual(saved.first(where: { $0.title == "Review" })?.parentTaskID, kept.id)
    }

    func testNamesOfferedAreFree() {
        XCTAssertEqual(ProjectNames.template(for: "Launch", taken: ["Launch"]), "Launch Template")
        XCTAssertEqual(ProjectNames.template(for: "Launch", taken: ["Launch", "launch template"]), "Launch Template 2")
        XCTAssertEqual(ProjectNames.project(from: "Launch Template", taken: ["Launch"]), "Launch 2")
        XCTAssertEqual(ProjectNames.project(from: "Launch Template"), "Launch")
        XCTAssertEqual(
            ProjectTemplatePicker.message(for: ProjectTemplateInstantiationError.creationFailed("duplicateName")),
            "That name is already used."
        )
    }
}
