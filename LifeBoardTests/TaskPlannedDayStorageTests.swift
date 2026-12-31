import CoreData
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// What a date change does to the stored planned day.
final class TaskPlannedDayStorageTests: XCTestCase {
    private var tasks: CoreDataTaskDefinitionRepository!
    private var container: NSPersistentContainer!

    override func setUpWithError() throws {
        container = NSPersistentContainer(name: "TaskPlannedDayStorageTests", managedObjectModel: try PersistenceTestModel.model())
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { failure = $1 }
        if let failure { throw failure }
        tasks = CoreDataTaskDefinitionRepository(container: container)
    }

    /// Rescue, Eva and task detail change the deadline. An old plan left in
    /// place kept the task on today.
    func testANewDeadlineEndsAPlanItContradicts() async throws {
        for (planned, due, survives) in [(-5, 1, false), (3, 1, false), (0, 1, true), (1, 4, true)] {
            let id = try await makeTask(planned: planned, due: -6)
            try await update(.init(id: id, dueDate: day(due)))
            let stored = try await plannedDay(of: id)
            XCTAssertEqual(stored, survives ? day(planned) : nil, "planned \(planned), due \(due)")
        }
    }

    func testSavingTheSameDeadlineLeavesThePlanAlone() async throws {
        let id = try await makeTask(planned: -2, due: 5)
        try await update(.init(id: id, title: "Renamed", dueDate: day(5)))
        let stored = try await plannedDay(of: id)
        XCTAssertEqual(stored, day(-2))
    }

    func testPlanningASomedayTaskBringsItBack() async throws {
        let id = try await makeTask(planned: -9, due: -9)
        let planning = CoreDataPlanningRepository(container: container)
        try await write { task in task.setValue(UnscheduledDisposition.someday.rawValue, forKey: "unscheduledDispositionRaw") }
        try await update(.init(id: id, plannedDate: day(1)))
        let summary = try await planning.fetchPlanningTasks(includeCompleted: false).first { $0.id == id }
        XCTAssertEqual(summary?.metadata.unscheduledDisposition, .inbox)
    }

    /// Eva's "do it Friday" is a day to do it, not only a deadline.
    func testEvaMovesThePlannedDayToo() async throws {
        let id = try await makeTask(planned: 0, due: 0)
        let pipeline = AssistantActionPipelineUseCase(repository: NoRuns(), taskRepository: tasks)
        let task: TaskDefinition? = try await withCheckedThrowingContinuation { continuation in
            tasks.fetchTaskDefinition(id: id) { continuation.resume(with: $0) }
        }
        _ = try await pipeline.updateTaskAsync(try XCTUnwrap(task), plan: .move(day(3)))
        let moved = try await plannedDay(of: id)
        XCTAssertEqual(moved, day(3))
        _ = try await pipeline.updateTaskAsync(try XCTUnwrap(task), plan: .move(nil))
        let dropped = try await plannedDay(of: id)
        XCTAssertNil(dropped)
    }

    private func day(_ offset: Int) -> Date {
        let calendar = Calendar.current
        return calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: Date())!)
    }

    private func makeTask(planned: Int, due: Int) async throws -> UUID {
        let request = CreateTaskDefinitionRequest(title: "Pay rent", projectID: ProjectConstants.inboxProjectID, plannedDate: day(planned), dueDate: day(due))
        let task: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            tasks.create(request: request) { continuation.resume(with: $0) }
        }
        return task.id
    }

    private func update(_ request: UpdateTaskDefinitionRequest) async throws {
        let _: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            tasks.update(request: request) { continuation.resume(with: $0) }
        }
    }

    private func plannedDay(of id: UUID) async throws -> Date? {
        try await CoreDataPlanningRepository(container: container).fetchPlanningTasks(includeCompleted: false)
            .first { $0.id == id }?.metadata.planningDay?.startDate()
    }

    private func write(_ change: @escaping @Sendable (NSManagedObject) -> Void) async throws {
        try await container.performBackgroundTask { context in
            for task in try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "TaskDefinition")) { change(task) }
            try context.save()
        }
    }
}

private final class NoRuns: AssistantActionRepositoryProtocol {
    func createRun(_ run: AssistantActionRunDefinition, completion: @escaping @Sendable (Result<AssistantActionRunDefinition, Error>) -> Void) { completion(.success(run)) }
    func updateRun(_ run: AssistantActionRunDefinition, completion: @escaping @Sendable (Result<AssistantActionRunDefinition, Error>) -> Void) { completion(.success(run)) }
    func fetchRun(id: UUID, completion: @escaping @Sendable (Result<AssistantActionRunDefinition?, Error>) -> Void) { completion(.success(nil)) }
    func fetchPendingRuns(threadID: String?, completion: @escaping @Sendable (Result<[AssistantActionRunDefinition], Error>) -> Void) { completion(.success([])) }
}
