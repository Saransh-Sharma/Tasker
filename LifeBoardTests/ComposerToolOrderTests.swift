import XCTest
@testable import LifeBoard

final class ComposerToolOrderTests: XCTestCase {
    private let all = ["task", "journal", "note", "habit", "mood", "metric", "tracker", "timeBlock", "scan", "voice"]

    func testPrimaryToolsThenMore() {
        XCTAssertEqual(
            ComposerToolOrder.visible(all, showsAll: false),
            ["task", "journal", "habit", "timeBlock", "scan", "more"]
        )
    }

    func testMoreShowsEveryOtherTool() {
        XCTAssertEqual(
            ComposerToolOrder.visible(all, showsAll: true),
            ["task", "journal", "habit", "timeBlock", "scan", "note", "mood", "metric", "tracker", "voice"]
        )
    }

    func testUnavailableToolsLeaveNoGap() {
        XCTAssertEqual(ComposerToolOrder.visible(["task", "habit"], showsAll: false), ["task", "habit"])
    }
}
