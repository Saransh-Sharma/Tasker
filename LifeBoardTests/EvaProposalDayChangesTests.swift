import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class EvaProposalDayChangesTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }

    private func makeCards(_ commands: [AssistantCommand], current: [UUID: TaskDefinition] = [:]) -> [EvaProposalCard] {
        EvaProposalDiff.filling(EvaProposalCardBuilder.build(commands: commands), commands: commands, currentTasks: current)
    }

    private func rename(_ taskID: UUID) -> AssistantCommand {
        .updateTaskFields(
            taskID: taskID, title: .set("New title"), details: .absent, priority: .absent, energy: .absent,
            category: .absent, context: .absent, lifeAreaID: .absent, tagIDs: .absent
        )
    }

    func testARowWithATimeBecomesATimedChange() throws {
        let task = TaskDefinition(title: "Write spec", dueDate: at(10, 15), scheduledStartAt: at(10, 15))
        let card = try XCTUnwrap(makeCards(
            [.updateTaskSchedule(
                taskID: task.id, scheduledStartAt: at(10, 11), scheduledEndAt: at(10, 12),
                estimatedDuration: nil, dueDate: nil
            )],
            current: [task.id: task]
        ).first)

        let change = EvaProposalDayChanges.change(for: card, calendar: calendar)
        XCTAssertEqual(change.taskID, task.id)
        XCTAssertEqual(change.before?.start, at(10, 15))
        XCTAssertEqual(change.target, .timed(DateInterval(start: at(10, 11), end: at(10, 12))))

        let edited = EvaProposalDayChanges.change(
            for: card,
            override: EvaProposalCardOverride(cardID: card.id, scheduledStartAt: at(11, 9), estimatedDuration: 900),
            calendar: calendar
        )
        XCTAssertEqual(edited.target, .timed(DateInterval(start: at(11, 9), duration: 900)))
    }

    func testAMoveToADayKeepsItsClockTime() throws {
        let task = TaskDefinition(title: "Call mom")
        let card = try XCTUnwrap(makeCards(
            [.updateTask(taskID: task.id, title: nil, dueDate: at(11, 0))], current: [task.id: task]
        ).first)
        XCTAssertEqual(EvaProposalDayChanges.change(for: card, calendar: calendar).target, .day(at(11, 0), keepsClock: false))

        var later = card
        later.kind = .deferred
        XCTAssertEqual(EvaProposalDayChanges.change(for: later, calendar: calendar).target, .day(at(11, 0), keepsClock: true))
    }

    func testTitleEditsOfferNoDay() {
        let rows = makeCards([rename(UUID())])
        let changes = EvaProposalDayChanges.changes(in: rows, selected: Set(rows.map(\.id)), calendar: calendar)
        XCTAssertEqual(changes.map(\.target), [ProposalDayChange.Target.none])
        XCTAssertNil(ProposalDayPreview.openingDay(for: changes, now: at(10, 9), calendar: calendar))
    }

    func testUncheckedRowsAreNotDrawnAndLeftoversKeepTheirReason() {
        let all = makeCards([rename(UUID()), rename(UUID())])
            + [EvaProposalCardBuilder.noOpCard(title: "Deep work", subtitle: "No 90 min slot")]
        XCTAssertEqual(EvaProposalDayChanges.changes(in: all, selected: [all[0].id], calendar: calendar).map(\.id), [all[0].id])
        XCTAssertEqual(EvaProposalDayChanges.notPlaced(in: all).map(\.reason), ["No 90 min slot"])
    }
}
