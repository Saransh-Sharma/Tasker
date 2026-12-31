import XCTest
@testable import LifeBoard

final class KeepOneTests: XCTestCase {
    private func task(
        _ title: String,
        minutes: Double = 30,
        priority: FocusPriorityBand = .medium,
        commitment: TaskCommitmentLevel = .standard,
        isReady: Bool = true
    ) -> PlanningTaskSummary {
        let id = UUID()
        return PlanningTaskSummary(
            id: id, title: title, estimatedDuration: minutes * 60,
            metadata: PlanningTaskMetadata(taskID: id, commitmentLevel: commitment),
            dependenciesReady: isReady, priority: priority
        )
    }

    func testKeepsOneAndMovesTheRest() throws {
        let urgent = task("Pay rent", priority: .urgent)
        let mustDo = task("Write spec", minutes: 90, commitment: .mustDo)
        let small = task("Archive brief", minutes: 5)
        let tasks = [small, urgent, mustDo]

        let plan = try XCTUnwrap(KeepOneScenarioBuilder.make(from: tasks))

        XCTAssertEqual(plan.keptID, mustDo.id, "Must do comes before priority")
        XCTAssertEqual(plan.decisions.map(\.taskID), [urgent.id, small.id])
        XCTAssertEqual(plan.decisions.map(\.destination), [.tomorrow, .tomorrow])
        XCTAssertTrue(
            Set(plan.decisions.map(\.taskID)).union([plan.keptID]).isSubset(of: Set(tasks.map(\.id))), "It never adds a task"
        )
    }

    func testKeepsSomethingThatCanBeStarted() throws {
        let blocked = task("Ship", commitment: .mustDo, isReady: false)
        let ready = task("Fix build", priority: .low)
        XCTAssertEqual(KeepOneScenarioBuilder.make(from: [blocked, ready])?.keptID, ready.id)
    }

    func testOneTaskLeavesNothingToChoose() {
        XCTAssertNil(KeepOneScenarioBuilder.make(from: []))
        XCTAssertNil(KeepOneScenarioBuilder.make(from: [task("Pay rent")]))
    }

    func testTheDraftKeepsPlacesAlreadyChosen() {
        let tasks = [task("A", commitment: .mustDo), task("B", priority: .high), task("C")]
        let later = Date().addingTimeInterval(5 * 24 * 60 * 60)
        var draft = FitDraft(day: FitDay(now: Date(), tasks: tasks))
        draft.move(tasks[1].id, to: .day(later))
        draft.keepOne()
        XCTAssertEqual(draft.destination(of: tasks[0].id), .today)
        XCTAssertEqual(draft.destination(of: tasks[1].id), .day(Calendar.current.startOfDay(for: later)))
        XCTAssertEqual(draft.destination(of: tasks[2].id), .tomorrow)
        XCTAssertFalse(draft.canKeepOne)
    }
}
