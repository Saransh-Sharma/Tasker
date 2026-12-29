import XCTest
@testable import LifeBoard

/// One receipt at a time above the page's bottom edge, the newest first.
final class HabitPageReceiptsTests: XCTestCase {
    private typealias Receipts = HabitPageReceipts

    func testAPauseTakesTheLogsPlace() {
        let log = UUID(), pause = UUID()
        let latest = Receipts.newest(old: [.log: log], new: [.log: log, .pause: pause])
        XCTAssertEqual(latest, .pause)
        XCTAssertEqual(Receipts.shown(live: [.log: log, .pause: pause], latest: latest), .pause)
    }

    func testClosingTheNewestShowsTheOneBefore() {
        XCTAssertEqual(Receipts.shown(live: [.log: UUID()], latest: .archive), .log)
        XCTAssertNil(Receipts.shown(live: [:], latest: .pause))
        XCTAssertNil(Receipts.newest(old: [.pause: UUID()], new: [:]))
    }
}
