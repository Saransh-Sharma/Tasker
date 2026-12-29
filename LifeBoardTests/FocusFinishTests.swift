import XCTest
import LifeBoardDomain
@testable import LifeBoard

/// "30 min on Write spec": is it done?
@MainActor
final class FocusFinishTests: XCTestCase {
    private let taskID = UUID()

    private func receipt(taskID: UUID?, outcome: FocusCompletionOutcome = .completed) -> FocusExecutionReceipt {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        return FocusExecutionReceipt(
            sessionID: UUID(), taskID: taskID, timeBlockID: nil,
            targetDuration: 1_800, actualFocusedDuration: 1_800, interruptionCount: 0,
            outcome: outcome, energyAfter: nil, reflection: nil,
            startedAt: start, endedAt: start.addingTimeInterval(1_800)
        )
    }

    private func makeModel(
        _ repository: InMemoryTaskDefinitionRepositoryStub,
        saveNote: @escaping @MainActor (String?) async -> Bool = { _ in true }
    ) throws -> FocusFinishModel {
        FocusFinishModel(
            question: try XCTUnwrap(.make(from: receipt(taskID: taskID), openTaskTitle: "Write spec")),
            tasks: FocusTaskCapability(
                completeTask: CompleteTaskDefinitionUseCase(repository: repository),
                tasks: repository
            ),
            saveNote: saveNote
        )
    }

    func testMarkDoneCompletesTheTaskAndUndoReopensIt() async throws {
        let repository = InMemoryTaskDefinitionRepositoryStub(seed: [TaskDefinition(id: taskID, title: "Write spec")])
        var savedNote: String?
        let model = try makeModel(repository) { note in savedNote = note; return true }
        XCTAssertEqual(model.question.title, "30 min on Write spec")

        let marked = await model.markDone(note: "  Draft sent ")
        XCTAssertTrue(marked)
        XCTAssertEqual(savedNote, "Draft sent")
        XCTAssertEqual(model.phase, .markedDone)
        XCTAssertEqual(repository.byID[taskID]?.isComplete, true)

        let reopened = await model.undo()
        XCTAssertTrue(reopened)
        XCTAssertEqual(repository.byID[taskID]?.isComplete, false)
        XCTAssertNil(repository.byID[taskID]?.dateCompleted)
    }

    func testKeepItOpenLeavesTheTask() async throws {
        let repository = InMemoryTaskDefinitionRepositoryStub(seed: [TaskDefinition(id: taskID, title: "Write spec")])
        let model = try makeModel(repository)
        let kept = await model.keepOpen()
        XCTAssertTrue(kept)
        XCTAssertEqual(model.phase, .keptOpen)
        XCTAssertEqual(repository.byID[taskID]?.isComplete, false)
    }

    func testAnUnsavedAnswerAsksAgain() async throws {
        let model = try makeModel(InMemoryTaskDefinitionRepositoryStub())
        let marked = await model.markDone()
        XCTAssertFalse(marked)
        XCTAssertEqual(model.phase, .asking)
        XCTAssertNotNil(model.errorMessage)
    }

    func testNoTaskNoQuestion() {
        XCTAssertNil(FocusFinishQuestion.make(from: receipt(taskID: nil), openTaskTitle: nil))
        XCTAssertNil(FocusFinishQuestion.make(from: receipt(taskID: taskID), openTaskTitle: nil), "Already done elsewhere.")
        XCTAssertNil(FocusFinishQuestion.make(from: receipt(taskID: taskID, outcome: .continueLater), openTaskTitle: "Write spec"))
    }

    func testStepsAreReadInOrderAndSavedAtOnce() async throws {
        let created = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let first = TaskDefinition(id: UUID(), parentTaskID: taskID, title: "Outline", createdAt: created)
        let second = TaskDefinition(id: UUID(), parentTaskID: taskID, title: "First draft", createdAt: created.addingTimeInterval(1))
        let repository = InMemoryTaskDefinitionRepositoryStub(seed: [second, first])
        let tasks = FocusTaskCapability(completeTask: CompleteTaskDefinitionUseCase(repository: repository), tasks: repository)

        let steps = await tasks.steps(of: taskID)
        XCTAssertEqual(steps.map(\.title), ["Outline", "First draft"])
        let saved = await tasks.setCompletion(taskID: first.id, to: true)
        XCTAssertTrue(saved)
        XCTAssertEqual(repository.byID[first.id]?.isComplete, true)
    }
}
