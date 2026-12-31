import XCTest
@testable import LifeBoard

/// Sections and tags from the project page: made, renamed, deleted, put back.
@MainActor
final class ProjectSectionsAndTagsTests: XCTestCase {
    private var store: ProjectOrganizeTestStore!

    override func setUp() async throws { store = try await ProjectOrganizeTestStore() }

    // MARK: Sections

    func testNewSectionsKeepTheOrderTheyWereMadeIn() async throws {
        for name in ["Design", "Build", "  Ship  "] {
            _ = try await store.organize.createSection(named: name, projectID: store.project.id)
        }
        let names = try await store.sectionNames()
        XCTAssertEqual(names, ["Design", "Build", "Ship"])
    }

    func testRenamingASectionKeepsItsTasks() async throws {
        let section = try await store.organize.createSection(named: "Design", projectID: store.project.id)
        let id = try await store.makeTask("Sketch", section: section.id)
        _ = try await store.organize.renameSection(section.id, projectID: store.project.id, to: "Drafts")
        let names = try await store.sectionNames()
        XCTAssertEqual(names, ["Drafts"])
        let task = try await store.task(id)
        XCTAssertEqual(task.sectionID, section.id)
    }

    func testDeletingASectionKeepsItsTasksAndUndoPutsThemBack() async throws {
        let section = try await store.organize.createSection(named: "Design", projectID: store.project.id)
        let open = try await store.makeTask("Sketch", section: section.id)
        let done = try await store.makeTask("Research", section: section.id, isComplete: true)
        let elsewhere = try await store.makeTask("Budget")

        let deletion = try await store.organize.deleteSection(section.id, projectID: store.project.id)
        XCTAssertEqual(deletion.keptCount, 1, "The receipt counts the tasks the page lists")
        var names = try await store.sectionNames()
        XCTAssertEqual(names, [])
        for id in [open, done, elsewhere] {
            let task = try await store.task(id)
            XCTAssertNil(task.sectionID)
            XCTAssertEqual(task.projectID, store.project.id)
        }

        try await store.organize.undo(deletion)
        names = try await store.sectionNames()
        XCTAssertEqual(names, ["Design"])
        let restored = try await store.task(open)
        XCTAssertEqual(restored.sectionID, section.id)
        let restoredDone = try await store.task(done)
        XCTAssertEqual(restoredDone.sectionID, section.id)
        XCTAssertTrue(restoredDone.isComplete)
        let untouched = try await store.task(elsewhere)
        XCTAssertNil(untouched.sectionID)
    }

    func testUndoLeavesATaskFiledElsewhereSince() async throws {
        let design = try await store.organize.createSection(named: "Design", projectID: store.project.id)
        let build = try await store.organize.createSection(named: "Build", projectID: store.project.id)
        let id = try await store.makeTask("Sketch", section: design.id)
        let deletion = try await store.organize.deleteSection(design.id, projectID: store.project.id)

        let tasks = store.dependencies.taskDefinitionRepository
        let request = UpdateTaskDefinitionRequest(id: id, sectionID: build.id)
        let _: TaskDefinition = try await repositoryValue { tasks.update(request: request, completion: $0) }

        try await store.organize.undo(deletion)
        let task = try await store.task(id)
        XCTAssertEqual(task.sectionID, build.id)
    }

    func testADeletedTaskIsNotCountedAsKept() async throws {
        let section = try await store.organize.createSection(named: "Design", projectID: store.project.id)
        let id = try await store.makeTask("Sketch", section: section.id)
        try await store.setDisposition(.deleted, on: id)
        let deletion = try await store.organize.deleteSection(section.id, projectID: store.project.id)
        XCTAssertEqual(deletion.keptCount, 0)
    }

    func testTwoSectionsCannotShareAName() async throws {
        _ = try await store.organize.createSection(named: "Design", projectID: store.project.id)
        let build = try await store.organize.createSection(named: "Build", projectID: store.project.id)
        await assertError(.nameTaken) { _ = try await self.store.organize.createSection(named: "design", projectID: self.store.project.id) }
        await assertError(.nameTaken) { _ = try await self.store.organize.renameSection(build.id, projectID: self.store.project.id, to: "DESIGN") }
        await assertError(.emptyName) { _ = try await self.store.organize.createSection(named: "  ", projectID: self.store.project.id) }
    }

    // MARK: Tags

    func testRenamingATagKeepsItOnItsTasks() async throws {
        let tag = try await store.organize.createTag(named: "bank")
        let id = try await store.makeTask("Pay rent", tags: [tag.id])
        for name in ["money", "Money"] {
            let renamed = try await store.organize.renameTag(tag.id, to: name)
            XCTAssertEqual(renamed.id, tag.id)
            let names = try await store.tagNames()
            XCTAssertEqual(names, [name], "A change of capitals is a rename too")
        }
        let task = try await store.task(id)
        XCTAssertEqual(task.tagIDs, [tag.id])
    }

    func testRenamingATagNeverMergesItIntoAnother() async throws {
        let bank = try await store.organize.createTag(named: "bank")
        _ = try await store.organize.createTag(named: "home")
        await assertError(.nameTaken) { _ = try await self.store.organize.renameTag(bank.id, to: "Home") }
        let names = try await store.tagNames()
        XCTAssertEqual(names, ["bank", "home"])
    }

    func testDeletingATagTakesItOffTasksAndUndoPutsItBack() async throws {
        let bank = try await store.organize.createTag(named: "bank")
        let home = try await store.organize.createTag(named: "home")
        let both = try await store.makeTask("Pay rent", tags: [bank.id, home.id])
        let one = try await store.makeTask("Clean", tags: [home.id])

        let deletion = try await store.organize.deleteTag(bank.id)
        XCTAssertEqual(deletion.keptCount, 1)
        var names = try await store.tagNames()
        XCTAssertEqual(names, ["home"])
        var task = try await store.task(both)
        XCTAssertEqual(task.tagIDs, [home.id])

        try await store.organize.undo(deletion)
        names = try await store.tagNames()
        XCTAssertEqual(names, ["bank", "home"])
        task = try await store.task(both)
        XCTAssertEqual(Set(task.tagIDs), [bank.id, home.id])
        let other = try await store.task(one)
        XCTAssertEqual(other.tagIDs, [home.id])
    }

    // MARK: Receipts

    func testDeletingLeavesAReceiptWhoseUndoWorks() async throws {
        let section = try await store.organize.createSection(named: "Design", projectID: store.project.id)
        for title in ["One", "Two", "Three", "Four"] { try await store.makeTask(title, section: section.id) }
        let reloads = LockedTestState(0)
        let page = ProjectOrganizeStore(projectID: store.project.id, dependencies: store.dependencies) { reloads.withValue { $0 += 1 } }
        await page.load()
        XCTAssertEqual(page.sections, [.init(id: section.id, name: "Design", taskCount: 4)])

        await page.deleteSection(section.id)
        XCTAssertEqual(page.receipts.shown?.message, "Section deleted · 4 tasks kept")
        XCTAssertEqual(page.sections, [])
        XCTAssertEqual(reloads.read(), 1)

        let undone = await page.receipts.undo()
        XCTAssertTrue(undone)
        XCTAssertEqual(page.sections, [.init(id: section.id, name: "Design", taskCount: 4)])
        XCTAssertEqual(reloads.read(), 2)
    }

    func testReceiptsNameWhatWasKept() {
        XCTAssertEqual(ProjectOrganizeCopy.sectionDeleted(kept: 0), "Section deleted")
        XCTAssertEqual(ProjectOrganizeCopy.sectionDeleted(kept: 1), "Section deleted · 1 task kept")
        XCTAssertEqual(ProjectOrganizeCopy.tagDeleted(kept: 2), "Tag deleted · 2 tasks kept")
        XCTAssertEqual(ProjectOrganizeCopy.templateSaved(tasks: 1), "Template saved · 1 task")
    }

    private func assertError(
        _ expected: ProjectOrganizeError,
        line: UInt = #line,
        _ work: @MainActor () async throws -> Void
    ) async {
        do {
            try await work()
            XCTFail("Expected \(expected)", line: line)
        } catch {
            XCTAssertEqual(error as? ProjectOrganizeError, expected, line: line)
        }
    }
}
