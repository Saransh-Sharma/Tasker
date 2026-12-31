import LifeBoardDomain
import LifeBoardUI
import XCTest
@testable import LifeBoard

final class EvaProposalOneTapTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private func inbox(_ title: String) -> AssistantCommand {
        .createInboxTask(
            projectID: UUID(), title: title, estimatedDuration: nil, lifeAreaID: nil,
            priority: nil, category: nil, details: nil, tagIDs: []
        )
    }

    func testApplyTitleAndLimit() {
        XCTAssertEqual(EvaProposalSelection.countTitle(1), "1 change")
        XCTAssertEqual(EvaProposalSelection.countTitle(2), "2 changes")
        XCTAssertEqual(EvaProposalSelection.applyTitle(2), "Apply 2")
        XCTAssertEqual(EvaProposalSelection.applyTitle(0), "Apply")
        XCTAssertEqual(EvaProposalSelection.receipt(2), "2 changes applied")

        let cards = EvaProposalCardBuilder.build(commands: (0..<6).map { inbox("Task \($0)") })
        XCTAssertEqual(EvaProposalSelection.suggested(in: cards).count, 4, "One tap must be able to apply what is checked")
        XCTAssertNil(EvaProposalSelection.limitFact(for: Array(cards.prefix(4))))
        XCTAssertEqual(EvaProposalSelection.limitFact(for: cards), "Up to 4 at a time")
    }

    func testUncheckedRowsAreNotApplied() {
        let commands = [inbox("Keep"), inbox("Leave")]
        let cards = EvaProposalCardBuilder.build(commands: commands)
        var selected = EvaProposalSelection.suggested(in: cards)
        XCTAssertEqual(selected.count, 2)
        selected.remove(cards[1].id)

        let envelope = EvaProposalCardBuilder.selectedEnvelope(
            from: AssistantCommandEnvelope(schemaVersion: 3, commands: commands, rationaleText: nil),
            selectedCardIDs: selected,
            cards: cards
        )
        XCTAssertEqual(envelope.commands, [commands[0]])
        XCTAssertEqual(EvaProposalSelection.applyTitle(selected.count), "Apply 1")
    }

    func testRowsThatCannotBeUndoneHereAreLeftOut() {
        let cards = EvaProposalCardBuilder.build(commands: [inbox("Keep"), .deleteTask(taskID: UUID())])
            + [EvaProposalCardBuilder.noOpCard(title: "Deep work", subtitle: "No 90 min slot")]
        XCTAssertEqual(EvaProposalSelection.rows(in: cards).map(\.title), ["Keep"])
        XCTAssertEqual(EvaProposalSelection.leftovers(in: cards).count, 2)
    }

    func testRowsReadBeforeAndAfter() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 9))!
        let eleven = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 11))!
        let tomorrow = calendar.date(from: DateComponents(year: 2026, month: 3, day: 11))!
        let lease = TaskDefinition(title: "Send the lease")
        let call = TaskDefinition(title: "Call mom", dueDate: now)
        let commands: [AssistantCommand] = [
            .updateTaskSchedule(
                taskID: lease.id, scheduledStartAt: eleven, scheduledEndAt: eleven.addingTimeInterval(1_800),
                estimatedDuration: 1_800, dueDate: nil
            ),
            .updateTask(taskID: call.id, title: nil, dueDate: tomorrow)
        ]
        let cards = EvaProposalDiff.filling(
            EvaProposalCardBuilder.build(commands: commands),
            commands: commands,
            currentTasks: [lease.id: lease, call.id: call]
        )
        let time = EvaEmptyStateFacts.clock(eleven, calendar: calendar)
        XCTAssertEqual(
            EvaProposalDiff.text(for: cards[0], now: now, calendar: calendar),
            "No time → Today \(time), \(30.minutesText)"
        )
        XCTAssertEqual(EvaProposalDiff.text(for: cards[1], now: now, calendar: calendar), "Today → Tomorrow")
    }

    /// Applied and undone both survive a relaunch, when the session is empty.
    func testPhaseComesBackFromTheSavedCard() {
        let runID = UUID()
        func phase(_ status: AssistantCardStatus, _ session: EvaProposalCardSession = .init()) -> EvaProposalPhase {
            .resolve(
                payload: AssistantCardPayload(cardType: .proposal, runID: runID, threadID: "t", status: status),
                session: session
            )
        }
        XCTAssertEqual(phase(.pending), .review)
        XCTAssertEqual(phase(.applied), .applied(undoRunID: nil))
        XCTAssertEqual(phase(.undone), .undone)
        var undone = EvaProposalCardSession()
        undone.undoneEvaRunIDs = [runID]
        XCTAssertEqual(phase(.applied, undone), .undone)
    }
}

private extension Int {
    var minutesText: String { LifeBoardDuration.text(minutes: self) }
}
