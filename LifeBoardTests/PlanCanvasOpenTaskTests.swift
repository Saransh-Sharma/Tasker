import XCTest
@testable import LifeBoard

/// A time block made for a task opens that task, and open time always takes a
/// tap. These hold the rules; whether a finger's tap reaches them is a gesture
/// question that only a UI test can answer.
@MainActor
final class PlanCanvasOpenTaskTests: XCTestCase {
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        // 2026-07-14 00:00 UTC, a whole number of quarter hours.
        Date(timeIntervalSince1970: 1_783_987_200 + TimeInterval(hour * 3_600 + minute * 60))
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    func testTimeBlockMadeForATaskOpensThatTask() {
        let taskID = UUID()
        let block = InternalTimeBlock(title: "Review pricing options", startAt: at(9), endAt: at(9, 20), taskID: taskID)
        var opened: [UUID] = []
        block.openTaskAction { opened.append($0) }?()
        XCTAssertEqual(opened, [taskID], "The task id, never the id of the block")
    }

    func testPlainFocusBlockHasNothingToOpen() {
        let block = InternalTimeBlock(title: "Focus", startAt: at(9), endAt: at(10))
        XCTAssertNil(block.openTaskAction { _ in })
    }

    func testReleasingAHoldIsNotATapButTheNextTouchIs() {
        var touch = PlanBlockTouch()
        XCTAssertTrue(touch.takesTap(at: at(9)))
        touch.held()
        touch.released(at: at(9))
        XCTAssertFalse(touch.takesTap(at: at(9)), "The release itself")
        XCTAssertTrue(touch.takesTap(at: at(9, 1)))
    }

    func testALostReleaseCostsOneTapNotAll() {
        var touch = PlanBlockTouch()
        touch.held()
        XCTAssertFalse(touch.takesTap(at: at(9)))
        XCTAssertTrue(touch.takesTap(at: at(9, 1)))
    }

    func testADropIsDrawnUntilTheStorePublishesIt() {
        let block = InternalTimeBlock(title: "Focus", startAt: at(9), endAt: at(10))
        let edit = PlanBlockEdit(block, startMinutes: 30, endMinutes: 30)
        XCTAssertTrue(edit.applies(to: block))
        var published = block
        published.startAt = at(9, 30)
        published.endAt = at(10, 30)
        XCTAssertFalse(edit.applies(to: published), "Else the move would be drawn twice")
    }

    func testShortBlocksHideTheirGrips() {
        XCTAssertFalse(PlanBlockTouch.showsGrips(height: 30))
        XCTAssertTrue(PlanBlockTouch.showsGrips(height: 44))
    }

    func testTappingOpenTimeAlwaysCreatesAheadOfNow() {
        let morning = FreeWindow(startAt: at(9), endAt: at(12))
        func slot(_ now: Date) -> FreeWindow? { PlanOpenTime.slot(in: morning, now: now, calendar: utc) }

        XCTAssertEqual(slot(at(8)), FreeWindow(startAt: at(9), endAt: at(10)))
        XCTAssertEqual(slot(at(10, 7)), FreeWindow(startAt: at(10, 15), endAt: at(11, 15)))
        XCTAssertEqual(slot(at(18, 5)), FreeWindow(startAt: at(18, 15), endAt: at(19, 15)), "Ended earlier today")
        XCTAssertNil(slot(at(23, 50)), "No quarter hour left today")
        XCTAssertNil(slot(at(33)), "Open time on a day that has gone by")
    }

    func testLaterTodayPreviewShowsTheRealTime() throws {
        let block = InternalTimeBlock(title: "Focus", startAt: at(9), endAt: at(10))
        var moved = block
        moved.startAt = at(18, 15)
        moved.endAt = at(19, 15)
        let mutation = PlanMutation.saveTimeBlock(before: block, after: moved)

        let text = try XCTUnwrap(PlanRepairCopy.laterTodayLanding(.moveLaterToday, mutation: mutation, workTitle: "Write spec"))
        XCTAssertEqual(text, "Write spec · \(at(18, 15).formatted(date: .omitted, time: .shortened))")
        XCTAssertNil(PlanRepairCopy.laterTodayLanding(.moveToAnotherDay, mutation: mutation, workTitle: "Write spec"))
    }
}
