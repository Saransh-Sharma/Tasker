import CoreData
import XCTest
@testable import LifeBoard

/// Every field the task screens can edit, through save, a fresh load and Undo.
@MainActor
final class TaskEditorFieldParityTests: XCTestCase {
    private var dependencies: PlanFeatureDependencies!

    /// Reported by the repository, or never edited on a task screen.
    private static let notCompared: Set<String> = ["updatedAt", "projectName", "isEveningTask"]
    private static let edited: Set<String> = [
        "title", "details", "projectID", "lifeAreaID", "sectionID", "priority", "type", "energy", "category",
        "context", "dueDate", "scheduledStartAt", "scheduledEndAt", "alertReminderTime", "tagIDs", "dependencies",
        "estimatedDuration", "subtasks", "repeatPattern", "recurrenceAnchor", "planningBucket", "weeklyOutcomeID",
        "planningDay"
    ]

    override func setUp() async throws {
        let container = NSPersistentContainer(name: "TaskEditorFieldParityTests", managedObjectModel: try PersistenceTestModel.model())
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { failure = $1 }
        if let failure { throw failure }
        container.viewContext.automaticallyMergesChangesFromParent = true
        dependencies = PlanFeatureDependencies(
            planningRepository: CoreDataPlanningRepository(container: container),
            taskDefinitionRepository: CoreDataTaskDefinitionRepository(container: container),
            projectRepository: CoreDataProjectRepository(container: container),
            tagRepository: CoreDataTagRepository(container: container),
            gamificationEngine: GamificationService(repository: CoreDataGamificationRepository(container: container)),
            taskTagLinkRepository: CoreDataTaskTagLinkRepository(container: container),
            taskDependencyRepository: CoreDataTaskDependencyRepository(container: container)
        )
    }

    func testEvaStepApprovalRejectsChangedChecklistAndDeduplicatesRetry() async throws {
        let id = try await makeTask("Archive brief")
        let editor = try await open(id)
        guard case .review(let original) = try await editor.evaChecklist(.review(id)) else {
            return XCTFail("Expected a review")
        }
        let otherWindow = try await open(id)
        let inserted = await otherWindow.addStep(titled: "Save original")
        XCTAssertTrue(inserted)
        let externalID = try XCTUnwrap(otherWindow.steps.first?.id)
        let words = "Check the meeting time"
        guard case .changed(let fresh) = try await editor.evaChecklist(.approve(original, title: words)) else {
            return XCTFail("A changed checklist must require another review")
        }
        XCTAssertEqual(fresh.steps.map(\.id), [externalID])
        XCTAssertNotEqual(original.id, fresh.id)
        guard case .added(_, let approval) = try await editor.evaChecklist(.approve(fresh, title: words)) else {
            return XCTFail("Expected one approved step")
        }
        let reopened = try await open(id)
        guard case .added(let replay, let sameID) = try await reopened.evaChecklist(.approve(fresh, title: words)) else {
            return XCTFail("Lost acknowledgment should return the committed receipt")
        }
        XCTAssertEqual(sameID, approval)
        XCTAssertEqual(replay.steps.filter { $0.title == words }.map(\.id), [approval])
        let addedLater = await otherWindow.addStep(titled: "Keep the copy")
        XCTAssertTrue(addedLater)
        let surviving = Set(otherWindow.steps.map(\.id))
        guard case .undone(let result) = try await reopened.evaChecklist(.undo(taskID: id, approvalID: approval)) else {
            return XCTFail("Undo should remove only Eva’s step")
        }
        XCTAssertEqual(Set(result.steps.map(\.id)), surviving)
        XCTAssertEqual(surviving.count, 2)
        do {
            _ = try await reopened.evaChecklist(.approve(fresh, title: words))
            XCTFail("An undone approval must not replay")
        } catch EvaChecklistFailure.changed {}
    }

    func testEvaStepUndoDefersToLaterChangesToTheApprovedStep() async throws {
        let id = try await makeTask("Write the brief")
        let editor = try await open(id)
        guard case .review(let review) = try await editor.evaChecklist(.review(id)),
              case .added(_, let step) = try await editor.evaChecklist(.approve(review, title: "Outline the brief")) else {
            return XCTFail("Expected an approved step")
        }
        let completed = await editor.setStep(step, isComplete: true)
        XCTAssertTrue(completed)
        do {
            _ = try await editor.evaChecklist(.undo(taskID: id, approvalID: step))
            XCTFail("Undo must preserve the other edit")
        } catch EvaChecklistFailure.changed {}
        let result = try await open(id)
        XCTAssertEqual(result.steps.map(\.id), [step])
        XCTAssertEqual(result.steps.first?.isComplete, true)
    }

    func testEveryFieldSurvivesSaveAndUndo() async throws {
        let id = try await makeTask("Pay rent")
        let step = try await makeTask("Find the bill")
        let blocker = try await makeTask("Get paid")
        let editor = try await open(id)
        let empty = facts(editor.draft)

        fill(editor, step: step, blocker: blocker)
        let filled = facts(editor.draft)
        for field in Self.edited { XCTAssertNotEqual(empty[field], filled[field], "\(field) was not edited") }

        // Setting every field: saved, then undone.
        let firstSave = await editor.save()
        XCTAssertNotNil(firstSave)
        try await assertStored(id, filled, "after save")
        await editor.undo()
        try await assertStored(id, empty, "after undo")

        // Clearing every field: a nil the store ignores would bring it back.
        fill(editor, step: step, blocker: blocker)
        await editor.save()
        let full = try await open(id)
        var cleared = full.draft
        cleared.details = nil
        cleared.lifeAreaID = nil
        cleared.sectionID = nil
        cleared.dueDate = nil
        cleared.alertReminderTime = nil
        cleared.estimatedDuration = nil
        cleared.repeatPattern = nil
        cleared.recurrenceAnchor = .scheduledDate
        cleared.weeklyOutcomeID = nil
        cleared.tagIDs = []
        cleared.dependencies = []
        cleared.subtasks = []
        full.draft = TaskEditorSchedule.setting(.anytime, on: cleared)
        let expected = facts(full.draft)
        let secondSave = await full.save()
        XCTAssertNotNil(secondSave)
        try await assertStored(id, expected, "after clearing")
        await full.undo()
        try await assertStored(id, filled, "after undoing the clear")
    }

    /// Each clearable field on its own, from the editor and from any other
    /// screen that writes the whole task.
    func testEachClearedFieldStaysClearedAfterReload() async throws {
        let step = try await makeTask("Find the bill")
        let blocker = try await makeTask("Get paid")
        let clears: [(field: String, clear: (inout TaskDefinition) -> Void)] = [
            ("details", { $0.details = nil }),
            ("lifeAreaID", { $0.lifeAreaID = nil }),
            ("sectionID", { $0.sectionID = nil }),
            ("dueDate", { $0.dueDate = nil }),
            ("scheduledStartAt", { $0.scheduledStartAt = nil; $0.scheduledEndAt = nil }),
            ("alertReminderTime", { $0.alertReminderTime = nil }),
            ("estimatedDuration", { $0.estimatedDuration = nil }),
            ("repeatPattern", { $0.repeatPattern = nil }),
            ("weeklyOutcomeID", { $0.weeklyOutcomeID = nil }),
            ("tagIDs", { $0.tagIDs = [] }),
            ("dependencies", { $0.dependencies = [] })
        ]
        for (field, clear) in clears {
            for throughEditor in [true, false] {
                let id = try await makeTask("Pay rent")
                let empty = facts(try await open(id).draft)
                let editor = try await open(id)
                fill(editor, step: step, blocker: blocker)
                editor.draft.subtasks = []
                await editor.save()
                let reopened = try await open(id)
                XCTAssertNotEqual(facts(reopened.draft)[field], empty[field], "\(field) was not saved")

                var task = reopened.draft.task
                clear(&task)
                if throughEditor {
                    reopened.draft.task = task
                    await reopened.save()
                } else if field != "tagIDs", field != "dependencies" {
                    // Links have repositories of their own.
                    try await replace(task)
                } else {
                    continue
                }
                let stored = facts(try await open(id).draft)
                XCTAssertEqual(stored[field], empty[field], "\(field) came back, editor: \(throughEditor)")
            }
        }
    }

    func testStepsParentAndCompletionSurvive() async throws {
        let id = try await makeTask("Plan trip")
        let parent = try await makeTask("Summer")
        let editor = try await open(id)
        let isAdded = await editor.addStep(titled: "  Book hotel ")
        XCTAssertTrue(isAdded)
        XCTAssertFalse(editor.hasUnsavedChanges, "The step is already saved")
        let stepID = try XCTUnwrap(editor.steps.first?.id)
        let isDone = await editor.setStep(stepID, isComplete: true)
        XCTAssertTrue(isDone)
        XCTAssertFalse(editor.parentCandidates.contains { $0.id == stepID }, "A task cannot be a step of its own step")

        editor.draft.parentTaskID = parent
        editor.draft.isComplete = true
        editor.draft.dateCompleted = Date(timeIntervalSinceReferenceDate: 800_000_000)
        await editor.save()

        let reopened = try await open(id)
        XCTAssertEqual(reopened.steps.map(\.title), ["Book hotel"])
        XCTAssertEqual(reopened.steps.first?.isComplete, true)
        XCTAssertEqual(reopened.draft.parentTaskID, parent)
        XCTAssertTrue(reopened.draft.isComplete)

        await editor.undo()
        let undone = try await open(id)
        XCTAssertNil(undone.draft.parentTaskID)
        XCTAssertFalse(undone.draft.isComplete)
        XCTAssertEqual(undone.steps.first?.isComplete, true, "Undoing the task leaves its steps alone")
    }

    // MARK: Helpers

    private func fill(_ editor: TaskEditorStore, step: UUID, blocker: UUID) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let start = calendar.date(byAdding: DateComponents(day: 2, hour: 15), to: today)!
        var draft = editor.draft
        draft.title = "Pay the rent"
        draft.details = "Bank app"
        draft.projectID = Self.ids[0]
        draft.lifeAreaID = Self.ids[1]
        draft.sectionID = Self.ids[2]
        draft.priority = .high
        draft.type = .evening
        draft.energy = .high
        draft.category = .finance
        draft.context = .computer
        draft.estimatedDuration = 45 * 60
        draft = TaskEditorSchedule.setting(.timed(start), on: draft)
        draft.dueDate = calendar.date(byAdding: .day, value: 5, to: today)
        draft.alertReminderTime = start.addingTimeInterval(-600)
        draft.tagIDs = [Self.ids[3]]
        draft.repeatPattern = .weekly([.monday, .thursday])
        draft.recurrenceAnchor = .completionDate
        draft.planningBucket = .nextWeek
        draft.weeklyOutcomeID = Self.ids[4]
        draft.subtasks = [step]
        let draftID = draft.task.id
        draft.dependencies = [TaskDependencyLinkDefinition(taskID: draftID, dependsOnTaskID: blocker, kind: .related)]
        editor.draft = draft
    }

    private static let ids = (0..<5).map { _ in UUID() }

    /// Read from the type itself, so a field added later is compared too.
    private func facts(_ draft: TaskEditorDraft) -> [String: String] {
        var facts: [String: String] = [:]
        for child in Mirror(reflecting: draft.task).children {
            guard let name = child.label, Self.notCompared.contains(name) == false else { continue }
            facts[name] = String(describing: child.value)
        }
        // Storage keeps an empty note as "", and gives a link an id of its own.
        facts["details"] = draft.task.details ?? ""
        facts["dependencies"] = draft.task.dependencies.map { "\($0.dependsOnTaskID) \($0.kind)" }.joined(separator: ",")
        facts["planningDay"] = String(describing: draft.planning.planningDay)
        return facts
    }

    private func assertStored(_ id: UUID, _ expected: [String: String], _ moment: String) async throws {
        let stored = facts(try await open(id).draft)
        for (field, value) in expected {
            XCTAssertEqual(stored[field], value, "\(field) \(moment)")
        }
    }

    private func open(_ id: UUID) async throws -> TaskEditorStore {
        let editor = TaskEditorStore(taskID: id, dependencies: dependencies)
        await editor.load()
        XCTAssertEqual(editor.loadState, .ready)
        return editor
    }

    private func replace(_ task: TaskDefinition) async throws {
        let repository = dependencies.taskDefinitionRepository
        let _: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            repository.update(task) { continuation.resume(with: $0) }
        }
    }

    private func makeTask(_ title: String) async throws -> UUID {
        let request = CreateTaskDefinitionRequest(title: title, projectID: ProjectConstants.inboxProjectID)
        let repository = dependencies.taskDefinitionRepository
        let task: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            repository.create(request: request) { continuation.resume(with: $0) }
        }
        return task.id
    }
}
