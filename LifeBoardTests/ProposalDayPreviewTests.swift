import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class ProposalDayPreviewTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    private func planningDay(_ day: Int) -> PlanningDay {
        PlanningDay(date: at(day, 12), timeZone: calendar.timeZone, calendar: calendar)
    }

    private func change(
        _ title: String,
        taskID: UUID? = UUID(),
        before: ProposalDayChange.Place? = nil,
        target: ProposalDayChange.Target
    ) -> ProposalDayChange {
        ProposalDayChange(id: UUID(), taskID: taskID, title: title, before: before, target: target)
    }

    private func timed(_ start: Date, minutes: Double = 30) -> ProposalDayChange.Target {
        .timed(DateInterval(start: start, duration: minutes * 60))
    }

    private func build(
        _ changes: [ProposalDayChange],
        notPlaced: [ProposalNotPlaced] = [],
        day: Int = 10,
        blocks: [InternalTimeBlock] = [],
        tasks: [PlanningTaskSummary] = [],
        staleIDs: Set<UUID> = []
    ) -> ProposalDayPreview {
        ProposalDayPreview.build(
            changes: changes, notPlaced: notPlaced, day: planningDay(day),
            blocks: blocks, tasks: tasks, staleIDs: staleIDs, now: at(10, 9), calendar: calendar
        )
    }

    /// The system puts a narrow no-break space before AM and PM.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    func testAMoveDrawsAGhostAndDimsTheBlockItLeaves() throws {
        let taskID = UUID()
        let block = InternalTimeBlock(title: "Write spec", startAt: at(10, 15), endAt: at(10, 15, 30), taskID: taskID)
        let other = InternalTimeBlock(title: "Review", startAt: at(10, 13), endAt: at(10, 14), taskID: UUID())
        let preview = build(
            [change("Write spec", taskID: taskID, before: .init(start: at(10, 15)), target: timed(at(10, 11)))],
            blocks: [block, other]
        )

        let ghost = try XCTUnwrap(preview.ghosts.first)
        XCTAssertEqual(preview.ghosts.count, 1)
        XCTAssertEqual(ghost.interval, DateInterval(start: at(10, 11), end: at(10, 11, 30)))
        XCTAssertEqual(preview.originIDs, [block.id.uuidString])
        XCTAssertEqual(plain(ProposalPreviewCopy.fact(ghost, calendar: calendar)), "from 3:00 PM")
        XCTAssertEqual(
            plain(ProposalPreviewCopy.spoken(ghost, calendar: calendar)),
            "Proposed: Write spec, 11:00 AM to 11:30 AM, was 3:00 PM"
        )
    }

    func testATimedTaskWithoutABlockIsDimmedByItsCanvasID() {
        let taskID = UUID()
        let task = PlanningTaskSummary(
            id: taskID, title: "Call mom", metadata: PlanningTaskMetadata(taskID: taskID), scheduledStartAt: at(10, 15)
        )
        let preview = build(
            [change("Call mom", taskID: taskID, before: .init(start: at(10, 15)), target: timed(at(10, 11)))],
            tasks: [task]
        )
        XCTAssertEqual(preview.originIDs, [PlanningFixedCommitment.taskIDPrefix + taskID.uuidString])
    }

    func testNothingIsDimmedOnceTheTaskIsWhereTheProposalPutIt() {
        let taskID = UUID()
        let block = InternalTimeBlock(title: "Write spec", startAt: at(10, 11), endAt: at(10, 11, 30), taskID: taskID)
        let preview = build([change("Write spec", taskID: taskID, target: timed(at(10, 11)))], blocks: [block])
        XCTAssertTrue(preview.originIDs.isEmpty)
    }

    func testANewTaskAndOneWithoutATimeSaySo() {
        let preview = build([
            change("Send the lease", before: .init(dueDate: at(10, 0)), target: timed(at(10, 11))),
            change("Buy stamps", taskID: nil, target: timed(at(10, 14)))
        ])
        XCTAssertEqual(preview.ghosts.map { ProposalPreviewCopy.fact($0, calendar: calendar) }, ["had no time", "New"])
        XCTAssertTrue(preview.originIDs.isEmpty)
        XCTAssertTrue(ProposalPreviewCopy.spoken(preview.ghosts[1], calendar: calendar).hasSuffix(", new"))
    }

    func testWhatDidNotFitKeepsItsReason() {
        let left = ProposalNotPlaced(id: UUID(), title: "Deep work", reason: "No 90 min slot")
        let preview = build([], notPlaced: [left])
        XCTAssertEqual(preview.notPlaced, [left])
        XCTAssertTrue(preview.ghosts.isEmpty)
    }

    func testStaleRowsAreFlaggedAndNotDrawn() {
        let changes = [
            change("Same", before: .init(start: at(10, 15)), target: timed(at(10, 11))),
            change("Moved", before: .init(start: at(10, 15)), target: timed(at(10, 12)))
        ]
        let preview = build(changes, staleIDs: [changes[1].id])
        XCTAssertTrue(preview.isStale)
        XCTAssertEqual(preview.ghosts.map(\.title), ["Same"], "Only what still holds is drawn")
        XCTAssertFalse(build([changes[0]], staleIDs: [changes[1].id]).isStale, "An unchecked row changes nothing")
    }

    func testEachDayDrawsItsOwnHalfOfAMove() throws {
        let taskID = UUID()
        let block = InternalTimeBlock(title: "Call mom", startAt: at(10, 15), endAt: at(10, 15, 30), taskID: taskID)
        let changes = [
            change("Call mom", taskID: taskID, before: .init(start: at(10, 15)), target: timed(at(12, 9))),
            change("Rename", target: .none)
        ]
        XCTAssertEqual(
            ProposalDayPreview.days(for: changes, now: at(10, 9), calendar: calendar),
            [planningDay(10), planningDay(12)]
        )
        XCTAssertEqual(ProposalDayPreview.openingDay(for: changes, now: at(10, 9), calendar: calendar), planningDay(12))

        let today = build(changes, blocks: [block])
        XCTAssertTrue(today.ghosts.isEmpty)
        XCTAssertEqual(today.originIDs, [block.id.uuidString])

        let thursday = build(changes, day: 12)
        XCTAssertEqual(thursday.ghosts.count, 1)
        XCTAssertTrue(thursday.originIDs.isEmpty)
        XCTAssertEqual(
            plain(ProposalPreviewCopy.fact(try XCTUnwrap(thursday.ghosts.first), calendar: calendar)),
            "from Tue 3:00 PM"
        )
    }

    func testADayMoveKeepsItsClockTimeOrIsAnytime() {
        let changes = [
            change("Timed", before: .init(start: at(10, 15), estimate: 45 * 60), target: .day(at(11, 0), keepsClock: true)),
            change("Untimed", target: .day(at(11, 0), keepsClock: true)),
            change("Date only", before: .init(start: at(10, 15)), target: .day(at(11, 0), keepsClock: false))
        ]
        let preview = build(changes, day: 11)
        XCTAssertEqual(preview.ghosts.map(\.interval), [DateInterval(start: at(11, 15), duration: 45 * 60)])
        XCTAssertEqual(preview.anytime, ["Untimed", "Date only"])
    }

    func testAGhostToMidnightStaysOnItsDay() {
        let preview = build([change("Late", target: timed(at(10, 23), minutes: 120))])
        XCTAssertEqual(preview.spans, [DateInterval(start: at(10, 23), end: at(10, 23, 59))])
    }
}
