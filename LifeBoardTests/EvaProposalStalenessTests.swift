import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Apply never writes over a task that changed after the proposal was made.
final class EvaProposalStalenessTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_783_987_200)

    private func task(_ title: String) -> TaskDefinition {
        TaskDefinition(title: title, dueDate: start, scheduledStartAt: start, updatedAt: start)
    }

    private func schedule(_ task: TaskDefinition) -> AssistantCommand {
        .updateTaskSchedule(
            taskID: task.id, scheduledStartAt: start.addingTimeInterval(3_600),
            scheduledEndAt: start.addingTimeInterval(5_400), estimatedDuration: 1_800, dueDate: nil
        )
    }

    private func makeCards(_ commands: [AssistantCommand], _ tasks: [TaskDefinition]) -> [EvaProposalCard] {
        EvaProposalDiff.filling(
            EvaProposalCardBuilder.build(
                commands: commands, taskTitleByID: Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0.title) })
            ),
            commands: commands,
            currentTasks: Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        )
    }

    private func byID(_ tasks: [TaskDefinition]) -> [UUID: TaskDefinition] {
        Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
    }

    func testDeletedFinishedAndMovedTasksAreLeftOut() {
        let same = task("Same"), gone = task("Gone"), done = task("Done"), moved = task("Call mom")
        let all = [same, gone, done, moved]
        let commands = all.map(schedule)
        let cards = makeCards(commands, all)

        var finished = done
        finished.isComplete = true
        var later = moved
        later.scheduledStartAt = start.addingTimeInterval(7_200)

        let stale = EvaProposalStaleness.staleIDs(in: cards, commands: commands, tasks: byID([same, finished, later]))
        XCTAssertEqual(stale, [cards[1].id, cards[2].id, cards[3].id])
        XCTAssertEqual(
            EvaProposalStaleness.note(skipping: [cards[3]]), "Changed since: Call mom"
        )

        let left = EvaProposalCardBuilder.selectedEnvelope(
            from: AssistantCommandEnvelope(schemaVersion: 3, commands: commands, rationaleText: nil),
            selectedCardIDs: Set(cards.map(\.id)).subtracting(stale), cards: cards
        )
        XCTAssertEqual(left.commands, [commands[0]], "Nothing is applied to the others")
    }

    /// Planning another day writes no field a task row shows, only its stamp.
    func testAChangeOfPlanningDayAloneIsAChange() {
        let original = task("Call mom")
        let cards = makeCards([schedule(original)], [original])
        var planned = original
        planned.updatedAt = start.addingTimeInterval(60)
        XCTAssertEqual(EvaProposalStaleness.staleIDs(in: cards, tasks: byID([planned])), [cards[0].id])
        XCTAssertTrue(EvaProposalStaleness.staleIDs(in: cards, tasks: byID([original])).isEmpty)
    }

    func testACardSavedWithoutAStampComparesItsFields() {
        let original = task("Call mom")
        var card = makeCards([schedule(original)], [original])[0]
        card.before?.updatedAt = nil
        var touched = original
        touched.updatedAt = start.addingTimeInterval(60)
        XCTAssertTrue(EvaProposalStaleness.staleIDs(in: [card], tasks: byID([touched])).isEmpty)
        touched.title = "Call dad"
        XCTAssertEqual(EvaProposalStaleness.staleIDs(in: [card], tasks: byID([touched])), [card.id])
    }

    func testNewTasksAndReopeningAFinishedOneAreNeverStale() {
        var done = task("Read")
        done.isComplete = true
        let commands: [AssistantCommand] = [
            .createTask(projectID: UUID(), title: "New"),
            .setTaskCompletion(taskID: done.id, isComplete: false, dateCompleted: nil)
        ]
        let cards = EvaProposalCardBuilder.build(commands: commands)
        XCTAssertTrue(EvaProposalStaleness.staleIDs(in: cards, commands: commands, tasks: byID([done])).isEmpty)
    }
}
