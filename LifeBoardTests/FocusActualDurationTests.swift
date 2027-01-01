import CoreData
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// A task's focused time is the sum of its ended sessions, worked out again
/// from the sessions each time.
final class FocusActualDurationTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var container: NSPersistentContainer!
    private var planning: CoreDataPlanningRepository!

    override func setUpWithError() throws {
        container = NSPersistentContainer(name: "FocusActualDuration", managedObjectModel: try PersistenceTestModel.model())
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { failure = $1 }
        if let failure { throw failure }
        planning = CoreDataPlanningRepository(container: container)
    }

    private func makeTask() async throws -> UUID {
        let tasks = CoreDataTaskDefinitionRepository(container: container)
        let request = CreateTaskDefinitionRequest(title: "Write spec", projectID: ProjectConstants.inboxProjectID)
        let task: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            tasks.create(request: request) { continuation.resume(with: $0) }
        }
        return task.id
    }

    /// Runs one session and returns the command that ended it.
    private func focus(on taskID: UUID, minutes: Double, from offset: TimeInterval = 0) async throws -> FocusSessionCommand {
        let startedAt = start.addingTimeInterval(offset)
        let session = try await planning.start(taskID: taskID, timeBlockID: nil, targetDuration: 1_500, at: startedAt)
        let end = FocusSessionCommand(
            sessionID: session.id, kind: .end(.completed), occurredAt: startedAt.addingTimeInterval(minutes * 60)
        )
        _ = try await planning.handle(end)
        return end
    }

    private func storedMinutes(_ taskID: UUID) async throws -> Double {
        let context = container.newBackgroundContext()
        return try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(entityName: "TaskDefinition")
            request.predicate = NSPredicate(format: "id == %@", taskID as CVarArg)
            let task = try XCTUnwrap(try context.fetch(request).first)
            return ((task.value(forKey: "actualDuration") as? NSNumber)?.doubleValue ?? 0) / 60
        }
    }

    func testPilotRequiresANewEndAndOneMinuteOfActiveFocus() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pilot = RetentionPilot(directory: directory, enabled: true, consent: { true })
        pilot.begin(eligible: true, build: "12", platform: .iPhone)
        let end = start.addingTimeInterval(120)
        var session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        session.recordManualFocusCompletion(at: end, pilot: pilot)
        session.state = .ended
        session.endedAt = end
        session.outcome = .completed
        session.accumulatedPauseDuration = 61
        session.recordManualFocusCompletion(at: end, pilot: pilot)
        session.accumulatedPauseDuration = 60
        session.recordManualFocusCompletion(at: end.addingTimeInterval(1), pilot: pilot)
        XCTAssertEqual(pilot.snapshot().map(\.name), [.start])

        session.recordManualFocusCompletion(at: end, pilot: pilot)
        XCTAssertTrue(pilot.snapshot().contains { $0.name == .dayZero })
    }

    func testConcurrentFocusFinishSavesActiveSecondsOnce() async throws {
        let task = try await makeTask()
        let session = try await planning.start(taskID: task, timeBlockID: nil, targetDuration: 1800, at: start)
        _ = try await planning.handle(.init(sessionID: session.id, kind: .pause, occurredAt: start.addingTimeInterval(120)))
        _ = try await planning.handle(.init(sessionID: session.id, kind: .resume, occurredAt: start.addingTimeInterval(180)))
        let owner = FocusSessionCommands(repository: planning)
        let end = start.addingTimeInterval(360)
        async let first = owner.end(sessionID: session.id, outcome: .completed, at: end)
        async let second = owner.end(sessionID: session.id, outcome: .completed, at: end)
        let results = try await [first, second]
        XCTAssertEqual(results.map(\.actualFocusedDuration), [300, 300])
        let history = try await planning.sessions(since: start.addingTimeInterval(-1))
        XCTAssertEqual(history.map(\.id), [session.id])
        let minutes = try await storedMinutes(task)
        XCTAssertEqual(minutes, 5, accuracy: 0.001)
    }

    func testRestoredFocusLinkDoesNotRestartAnEndedSession() async throws {
        let id = try await makeTask()
        let running = try await planning.start(taskID: id, timeBlockID: nil, targetDuration: 1800, at: start)
        let pause = start.addingTimeInterval(720)
        _ = try await planning.handle(.init(sessionID: running.id, kind: .pause, occurredAt: pause))
        let reopened = CoreDataPlanningRepository(container: container)
        let found = try await FocusSessionLink.resolve(running.id, in: reopened)
        let paused = try XCTUnwrap(found)
        let later = pause.addingTimeInterval(3600)
        XCTAssertEqual(paused.id, running.id)
        XCTAssertEqual(paused.state, .paused)
        XCTAssertEqual(paused.targetDuration - paused.focusedDuration(at: later), 1080)
        _ = try await planning.handle(.init(sessionID: running.id, kind: .end(.completed), occurredAt: later))
        let ended = try await FocusSessionLink.resolve(running.id, in: reopened)
        let missing = try await FocusSessionLink.resolve(UUID(), in: reopened)
        let active = try await FocusSessionLink.resolve(nil, in: reopened)
        XCTAssertEqual(ended?.state, .ended)
        XCTAssertNil(missing)
        XCTAssertNil(active)
        let history = try await planning.sessions(since: nil)
        XCTAssertEqual(history.map(\.id), [running.id])
        let minutes = try await storedMinutes(id)
        XCTAssertEqual(minutes, 12, accuracy: 0.001)
    }

    func testEndedSessionsSumOntoTask() async throws {
        let taskID = try await makeTask()
        let otherID = try await makeTask()
        _ = try await focus(on: taskID, minutes: 25)
        _ = try await focus(on: otherID, minutes: 50, from: 4_000)
        _ = try await focus(on: taskID, minutes: 15, from: 8_000)

        let minutes = try await storedMinutes(taskID)
        XCTAssertEqual(minutes, 40, accuracy: 0.01)
    }

    func testARunningSessionAddsNothingUntilItEnds() async throws {
        let taskID = try await makeTask()
        let session = try await planning.start(taskID: taskID, timeBlockID: nil, targetDuration: 1_500, at: start)
        _ = try await planning.handle(.init(sessionID: session.id, kind: .pause, occurredAt: start.addingTimeInterval(600)))
        let running = try await storedMinutes(taskID)
        XCTAssertEqual(running, 0)

        // Ten minutes paused are not focus.
        _ = try await planning.handle(.init(sessionID: session.id, kind: .resume, occurredAt: start.addingTimeInterval(1_200)))
        _ = try await planning.handle(.init(sessionID: session.id, kind: .end(.stopped), occurredAt: start.addingTimeInterval(1_500)))
        let ended = try await storedMinutes(taskID)
        XCTAssertEqual(ended, 15, accuracy: 0.01)
    }

    func testReplayDoesNotDoubleCount() async throws {
        let taskID = try await makeTask()
        let end = try await focus(on: taskID, minutes: 25)
        _ = try await planning.handle(end)
        _ = try await planning.handle(.init(
            sessionID: end.sessionID, kind: .end(.completed), occurredAt: end.occurredAt.addingTimeInterval(600)
        ))
        let minutes = try await storedMinutes(taskID)
        XCTAssertEqual(minutes, 25, accuracy: 0.01)

        // Sync can deliver one session as two rows.
        let stored = try await planning.session(id: end.sessionID)
        let session = try XCTUnwrap(stored)
        XCTAssertEqual(TaskFocusTime.total(for: taskID, in: [session, session]), 1_500, accuracy: 0.01)
    }

    func testUndoOfAFinishedSessionRemovesItsMinutes() async throws {
        let taskID = try await makeTask()
        _ = try await focus(on: taskID, minutes: 25)
        let undone = try await focus(on: taskID, minutes: 15, from: 4_000)

        let context = container.newBackgroundContext()
        try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(entityName: "FocusSession")
            request.predicate = NSPredicate(format: "id == %@", undone.sessionID as CVarArg)
            context.delete(try XCTUnwrap(try context.fetch(request).first))
            try FocusTimeRollup.refresh(taskID: taskID, in: context)
            try context.save()
        }
        let minutes = try await storedMinutes(taskID)
        XCTAssertEqual(minutes, 25, accuracy: 0.01)
    }

    func testFactsStandAloneOrTogether() {
        XCTAssertEqual(TaskFocusTime.facts(planned: 1_500, focused: 2_400), "25 min planned · 40 min focused")
        XCTAssertEqual(TaskFocusTime.facts(planned: nil, focused: 2_400), "40 min focused")
        XCTAssertEqual(TaskFocusTime.facts(planned: 1_500, focused: 0), "25 min planned")
        XCTAssertNil(TaskFocusTime.facts(planned: nil, focused: 10))
    }
}
