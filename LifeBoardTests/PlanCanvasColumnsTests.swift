import XCTest
@testable import LifeBoard

final class PlanCanvasColumnsTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ id: String, _ start: Double, _ end: Double) -> PlanCanvasColumns.Item {
        .init(id: id, title: id.uppercased(), start: base.addingTimeInterval(start * 3_600), end: base.addingTimeInterval(end * 3_600))
    }

    func testOverlapsShareTheWidth() throws {
        let placements = PlanCanvasColumns.placements(for: [item("a", 9, 10), item("b", 9.5, 11)])
        let frames = try ["a", "b"].map { id -> PlanCanvasColumns.Frame in
            let place = try XCTUnwrap(placements[id])
            return PlanCanvasColumns.frame(lane: place.lane, laneCount: place.laneCount, availableWidth: 306, spacing: 6)
        }
        XCTAssertEqual(frames, [.init(x: 0, width: 150), .init(x: 156, width: 150)])
    }

    func testChainsOfOverlapsUseTheFewestColumns() {
        // a meets b, b meets c, c meets d; a and c never meet, nor b and d.
        let chain = [item("a", 9, 10.5), item("b", 10, 11.5), item("c", 11, 12.5), item("d", 12, 13)]
        let placements = PlanCanvasColumns.placements(for: chain)
        XCTAssertEqual(Set(placements.values.map(\.laneCount)), [2])
        XCTAssertEqual(placements["a"]?.lane, placements["c"]?.lane)
        XCTAssertEqual(placements["b"]?.lane, placements["d"]?.lane)
        XCTAssertNotEqual(placements["a"]?.lane, placements["b"]?.lane)
    }

    /// A ten-minute card is drawn half an hour tall.
    func testShortCardsDoNotCoverTheNextOne() {
        let items = [item("a", 9, 9 + 1.0 / 6), item("b", 9.25, 10)]
        XCTAssertEqual(PlanCanvasColumns.placements(for: items)["b"]?.laneCount, 1)
        XCTAssertEqual(PlanCanvasColumns.placements(for: items, shortestDrawn: 1_800)["b"]?.laneCount, 2)
        XCTAssertTrue(PlanCanvasColumns.overlaps(in: items).isEmpty, "Side by side, but not a clash")
    }

    func testOverlapsNameEachPairOnce() {
        let pairs = PlanCanvasColumns.overlaps(in: [item("c", 10, 11), item("a", 9, 10.5), item("b", 10.5, 12)])
        XCTAssertEqual(pairs.map(\.names), ["A · C", "C · B"])
        XCTAssertEqual(pairs.first?.start, base.addingTimeInterval(10 * 3_600))
    }

    func testHourLabelStepsAsideForNow() {
        func shift(_ label: CGFloat) -> CGFloat {
            PlanCanvasGeometry.hourLabelShift(labelY: label, nowY: 100, clearance: 20)
        }
        XCTAssertEqual(shift(95), -15, "Before now, up to 20 above it")
        XCTAssertEqual(shift(108), 12, "After now, down to 20 below it")
        XCTAssertEqual(shift(130), 0)
        XCTAssertEqual(PlanCanvasGeometry.hourLabelShift(labelY: 95, nowY: nil, clearance: 20), 0)
    }

    func testTodayOpensWithNowInTheUpperThird() {
        XCTAssertLessThan(PlanCanvasGeometry.initialAnchor(isToday: true).y, 1.0 / 3)
    }

    func testOpenTimeLabelStartsBelowACardDrawnPastItsEnd() {
        XCTAssertEqual(PlanCanvasColumns.labelInset(windowTop: 100, cards: [40...80, 82...112]), 12)
        XCTAssertEqual(PlanCanvasColumns.labelInset(windowTop: 100, cards: [100...100]), 0)
    }

    func testFixedBlockIsOnTheDayOnce() {
        let block = InternalTimeBlock(title: "Gym", startAt: base, endAt: base.addingTimeInterval(3_600), isFixed: true)
        let event = PlanningFixedCommitment(
            id: "event", title: "Standup", startAt: base, endAt: base.addingTimeInterval(900), source: .externalCalendar
        )
        let twin = PlanningFixedCommitment(
            id: block.id.uuidString, title: block.title, startAt: block.startAt, endAt: block.endAt, source: .internalBlock
        )
        let day = PlanDaySnapshot(
            day: PlanningDay(date: base),
            capacity: CapacityBudget(
                workingDuration: 0, fixedCalendarDuration: 0, internalFixedDuration: 0,
                bufferDuration: 0, plannedEstimatedDuration: 0, missingEstimateCount: 0
            ),
            commitments: [event, twin], blocks: [block], plannedTasks: [], unscheduledTasks: [], generatedAt: base
        )
        XCTAssertEqual(day.commitmentsWithoutBlocks.map(\.id), ["event"])
    }
}
