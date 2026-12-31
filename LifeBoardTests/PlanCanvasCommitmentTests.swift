import XCTest
@testable import LifeBoard

/// The day canvas mixes the app's own tasks with calendar events; only the
/// events are the calendar's, and only the tasks open.
@MainActor
final class PlanCanvasCommitmentTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_783_987_200)

    private func commitment(id: String, source: PlanningFixedCommitment.Source) -> PlanningFixedCommitment {
        PlanningFixedCommitment(
            id: id,
            title: "Write spec",
            startAt: start,
            endAt: start.addingTimeInterval(3_600),
            source: source
        )
    }

    func testInternalTaskOpensAndIsNotCalendar() {
        let id = UUID()
        let task = commitment(id: "task:" + id.uuidString, source: .internalBlock)
        XCTAssertEqual(task.taskID, id)
        XCTAssertNil(task.detail)
        XCTAssertFalse(task.timeLine.contains("Calendar"))
    }

    func testCalendarEventHasNoTaskAndSaysCalendar() {
        let event = commitment(id: "task:" + UUID().uuidString, source: .externalCalendar)
        XCTAssertNil(event.taskID, "The source decides, whatever the calendar's id looks like")
        XCTAssertEqual(event.detail, "from Calendar")
        XCTAssertTrue(event.timeLine.hasSuffix("from Calendar"))
    }

    func testFixedBlockIsNeitherATaskNorACalendarEvent() {
        let block = commitment(id: UUID().uuidString, source: .internalBlock)
        XCTAssertNil(block.taskID, "A block's own id is not a task id")
        XCTAssertNil(block.detail)
    }
}
