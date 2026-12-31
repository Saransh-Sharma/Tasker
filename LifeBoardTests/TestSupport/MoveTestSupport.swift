import CoreData
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// The real task store, planning ledger and move use case, in memory. Every
/// caller that moves a task is tested against it, because the promise is about
/// what ends up stored and what one Undo puts back.
final class MoveTestStore: @unchecked Sendable {
    let tasks: CoreDataTaskDefinitionRepository
    let planning: CoreDataPlanningRepository
    let moves: MoveTaskUseCase
    let pipeline: AssistantActionPipelineUseCase
    private let calendar = Calendar.current

    init() throws {
        let container = NSPersistentContainer(name: "MoveTestStore", managedObjectModel: try PersistenceTestModel.model())
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { failure = $1 }
        if let failure { throw failure }
        // As the app does, so a read after a move sees the move.
        container.viewContext.automaticallyMergesChangesFromParent = true
        tasks = CoreDataTaskDefinitionRepository(container: container)
        planning = CoreDataPlanningRepository(container: container)
        moves = MoveTaskUseCase(container: container, planning: planning)
        pipeline = AssistantActionPipelineUseCase(repository: MoveTestRuns(), taskRepository: tasks)
        pipeline.moveTasks = moves
    }

    /// Midnight, `offset` days from today.
    func day(_ offset: Int) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: Date())!)
    }

    func time(_ hour: Int, on offset: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day(offset))!
    }

    func makeTask(planned: Int?, due: Date?, start: Date? = nil) async throws -> UUID {
        var request = CreateTaskDefinitionRequest(title: "Pay rent", projectID: ProjectConstants.inboxProjectID)
        request.plannedDate = planned.map(day)
        request.dueDate = due
        request.scheduledStartAt = start
        request.scheduledEndAt = start?.addingTimeInterval(45 * 60)
        let task: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            tasks.create(request: request) { continuation.resume(with: $0) }
        }
        return task.id
    }

    func definition(_ id: UUID) async throws -> TaskDefinition {
        let task: TaskDefinition? = try await withCheckedThrowingContinuation { continuation in
            tasks.fetchTaskDefinition(id: id) { continuation.resume(with: $0) }
        }
        return try XCTUnwrap(task)
    }

    func stored(_ id: UUID) async throws -> MovableTask {
        let found = try await moves.tasks(ids: [id])
        return try XCTUnwrap(found.first)
    }

    func makeBlock(for taskID: UUID, at start: Date) async throws {
        try await planning.saveTimeBlock(
            InternalTimeBlock(title: "Pay rent", startAt: start, endAt: start.addingTimeInterval(60 * 60), taskID: taskID)
        )
    }

    func blockStarts() async throws -> [Date] {
        try await planning.fetchTimeBlocks(from: .distantPast, to: .distantFuture).map(\.startAt)
    }

    func appliedReceipts() async throws -> [PlanningReceiptRecord] {
        try await planning.fetchMutationReceipts(since: nil).filter { $0.state == .applied }
    }

    /// Proposes, confirms and applies, as Eva, Rescue and Home's replan do.
    func run(_ commands: [AssistantCommand]) async throws -> UUID {
        let envelope = AssistantCommandEnvelope(schemaVersion: 3, commands: commands)
        let proposed: AssistantActionRunDefinition = try await withCheckedThrowingContinuation { continuation in
            pipeline.propose(threadID: "move-test", envelope: envelope) { continuation.resume(with: $0) }
        }
        let _: AssistantActionRunDefinition = try await withCheckedThrowingContinuation { continuation in
            pipeline.confirm(runID: proposed.id) { continuation.resume(with: $0) }
        }
        let _: AssistantActionRunDefinition = try await withCheckedThrowingContinuation { continuation in
            pipeline.applyConfirmedRun(id: proposed.id) { continuation.resume(with: $0) }
        }
        return proposed.id
    }

    func undoRun(_ id: UUID) async throws {
        let _: AssistantActionRunDefinition = try await withCheckedThrowingContinuation { continuation in
            pipeline.undoAppliedRun(id: id) { continuation.resume(with: $0) }
        }
    }
}

private final class MoveTestRuns: AssistantActionRepositoryProtocol {
    private let runs = LockedTestState<[UUID: AssistantActionRunDefinition]>([:])

    func createRun(_ run: AssistantActionRunDefinition, completion: @escaping @Sendable (Result<AssistantActionRunDefinition, Error>) -> Void) {
        runs.withValue { $0[run.id] = run }
        completion(.success(run))
    }

    func updateRun(_ run: AssistantActionRunDefinition, completion: @escaping @Sendable (Result<AssistantActionRunDefinition, Error>) -> Void) {
        runs.withValue { $0[run.id] = run }
        completion(.success(run))
    }

    func fetchRun(id: UUID, completion: @escaping @Sendable (Result<AssistantActionRunDefinition?, Error>) -> Void) {
        completion(.success(runs.read()[id]))
    }

    func fetchPendingRuns(threadID: String?, completion: @escaping @Sendable (Result<[AssistantActionRunDefinition], Error>) -> Void) {
        completion(.success([]))
    }
}
