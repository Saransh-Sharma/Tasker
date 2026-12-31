import XCTest
@testable import LifeBoard

/// The repair deck offers each choice once, always with a way to change nothing,
/// and names the work it is asking about.
final class PlanRepairDeckActionsTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_783_987_200)

    private func proposal(
        _ actions: [PlanRepairAction],
        taskID: UUID? = nil,
        timeBlockID: UUID? = nil
    ) -> PlanRepairProposal {
        PlanRepairProposal(
            id: UUID(),
            trigger: .missedPlannedWork,
            taskID: taskID,
            timeBlockID: timeBlockID,
            actions: actions,
            explanation: "This time block has passed.",
            createdAt: start
        )
    }

    private func snapshot(blocks: [InternalTimeBlock], tasks: [PlanningTaskSummary]) -> PlanDaySnapshot {
        PlanDaySnapshot(
            day: PlanningDay(year: 2026, month: 7, day: 14, timeZoneIdentifier: "UTC"),
            capacity: CapacityBudget(
                workingDuration: 0,
                fixedCalendarDuration: 0,
                internalFixedDuration: 0,
                bufferDuration: 0,
                plannedEstimatedDuration: 0,
                missingEstimateCount: 0
            ),
            commitments: [],
            blocks: blocks,
            plannedTasks: tasks,
            unscheduledTasks: [],
            generatedAt: start
        )
    }

    func testKeepAsIsIsAlwaysOffered() {
        // The seven a passed time block offers, in the service's order.
        let passed = proposal([.resume, .moveLaterToday, .moveToAnotherDay, .split, .defer, .leaveUnchanged, .askEva])
        XCTAssertEqual(
            PlanRepairDeck.visibleActions(for: passed),
            [.resume, .moveLaterToday, .moveToAnotherDay, .split, .defer, .leaveUnchanged]
        )
        XCTAssertEqual(PlanRepairDeck.visibleActions(for: proposal([.resume])), [.resume, .leaveUnchanged])
        XCTAssertTrue(PlanRepairDeck.visibleActions(for: nil).isEmpty)
    }

    func testEachActionAppearsOnce() {
        let repeated = proposal([.split, .leaveUnchanged, .split, .moveToAnotherDay, .leaveUnchanged])
        XCTAssertEqual(PlanRepairDeck.visibleActions(for: repeated), [.split, .moveToAnotherDay, .leaveUnchanged])
    }

    func testDeckNamesTheWorkAndWhenItWas() throws {
        let taskID = UUID()
        let block = InternalTimeBlock(
            title: "Focus",
            startAt: start,
            endAt: start.addingTimeInterval(3_600),
            taskID: taskID
        )
        let day = snapshot(
            blocks: [block],
            tasks: [PlanningTaskSummary(id: taskID, title: "Write spec", metadata: .init(taskID: taskID))]
        )

        let subject = try XCTUnwrap(PlanRepairSubject.resolve(proposal([.resume], taskID: taskID, timeBlockID: block.id), in: day))
        XCTAssertEqual(subject.title, "Write spec")
        XCTAssertEqual(try XCTUnwrap(subject.detail).hasPrefix("Was "), true)

        let untitledTask = PlanRepairSubject.resolve(proposal([.resume], timeBlockID: block.id), in: day)
        XCTAssertEqual(untitledTask?.title, "Focus", "A block with no task goes by its own name")
        XCTAssertNil(PlanRepairSubject.resolve(proposal([.split]), in: day), "A full day is not one piece of work")
    }
}
