import XCTest
@testable import LifeBoard

/// The two ways into a project page: Plan's menu and any task.
@MainActor
final class ProjectDoorTests: XCTestCase {
    private var router: AppRouter!

    override func setUp() async throws {
        router = AppRouter(defaults: try XCTUnwrap(UserDefaults(suiteName: "ProjectDoorTests.\(UUID().uuidString)")))
    }

    func testPlansProjectsListOpensTheProjectPage() async throws {
        let store = try await ProjectOrganizeTestStore()
        _ = try await store.templates.save(projectID: store.project.id)
        // The closure the shell gives Plan.
        let router = try XCTUnwrap(router)
        let sheet = ProjectsSheetStore(repository: store.dependencies.projectRepository) {
            router.push(.project($0), in: .plan)
        }
        await sheet.load()
        XCTAssertEqual(sheet.projects.map(\.id), [store.project.id], "Templates are not projects to open")

        sheet.open(store.project.id)
        XCTAssertEqual(router.path(for: .plan), [.project(store.project.id)])
        XCTAssertEqual(router.selectedDestination, .plan)
    }

    func testANewProjectNeedsAFreeName() async throws {
        let store = try await ProjectOrganizeTestStore()
        let sheet = ProjectsSheetStore(repository: store.dependencies.projectRepository) { _ in }
        let taken = await sheet.add(named: "launch")
        XCTAssertNil(taken)
        XCTAssertEqual(sheet.failure, "That name is already used.")
        let made = await sheet.add(named: " Garden ")
        XCTAssertNotNil(made)
        await sheet.load()
        XCTAssertEqual(sheet.projects.map(\.name), ["Garden", "Launch"])
    }

    /// Back must return to the task, so the page opens in the tab the task is in.
    func testATasksProjectOpensInTheSameTabAfterSaving() async throws {
        let taskID = UUID(), projectID = UUID()
        router.push(.taskDetail(taskID), in: .home)
        let router = try XCTUnwrap(router)
        let pathWhenSaved = LockedTestState<[AppRoute]>([])
        let door = ProjectDoor(router: router) { pathWhenSaved.write(router.path(for: .home)) }

        await door.open(projectID)
        XCTAssertEqual(pathWhenSaved.read(), [.taskDetail(taskID)], "Unsaved words are saved before leaving")
        XCTAssertEqual(router.path(for: .home), [.taskDetail(taskID), .project(projectID)])
        XCTAssertEqual(router.selectedDestination, .home)
    }
}
