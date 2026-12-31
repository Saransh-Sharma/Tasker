import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class HomeDayRitualTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: hour, minute: minute))!
    }

    private func row(
        _ stage: DayLoopStage, _ now: Date, marks: HomeDayMarks = .init(),
        picked: Int = 3, open: Int = 4, snoozed: Bool = false
    ) -> HomeDayRitual? {
        HomeDayLoopResolution.ritual(
            for: stage, marks: marks, pickedCount: picked, openCount: open,
            closeIsSnoozed: snoozed, now: now, calendar: calendar
        )
    }

    /// Title and fact, with the formatter's narrow space made plain.
    private func words(_ ritual: HomeDayRitual?) -> String? {
        ritual.map { [$0.title, $0.fact].compactMap { $0 }.joined(separator: " · ") }?
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    func testRowForEveryStage() {
        let opened = HomeDayMarks(isOpened: true, openedAt: at(9, 12))
        let closed = HomeDayMarks(isOpened: true, isClosed: true, openedAt: at(9, 12), closedAt: at(21, 12))

        XCTAssertEqual(words(row(.commit, at(8))), "Start the day · 3 picked")
        XCTAssertEqual(words(row(.act, at(10), marks: opened)), "Day started · 9:12 AM")
        XCTAssertEqual(row(.act, at(10), marks: opened)?.route, .dayOpen(at(10)))
        XCTAssertEqual(words(row(.act, at(14), marks: opened)), "Close the day · 4 left")
        XCTAssertEqual(words(row(.act, at(14))), "Close the day · 4 left")
        XCTAssertEqual(words(row(.repair, at(14))), "Close the day · 4 left")
        XCTAssertEqual(words(row(.close, at(19))), "Close the day · 4 left")
        XCTAssertEqual(words(row(.rest, at(22), marks: closed)), "Day closed · 9:12 PM")
        XCTAssertEqual(row(.rest, at(22), marks: closed)?.route, .dayClose(at(22)))

        for stage in DayLoopStage.allCases {
            for hour in 0..<24 { XCTAssertNotNil(row(stage, at(hour)), "\(stage) at \(hour)") }
        }
    }

    func testAnAbsentNumberIsLeftOut() {
        // Before any pick, the row says how many tasks today holds.
        XCTAssertEqual(words(row(.commit, at(8), picked: 0)), "Start the day · 4 tasks")
        XCTAssertEqual(words(row(.commit, at(8), picked: 0, open: 1)), "Start the day · 1 task")
        XCTAssertEqual(words(row(.commit, at(8), picked: 0, open: 0)), "Start the day")
        XCTAssertEqual(words(row(.close, at(19), open: 0)), "Close the day")
        XCTAssertEqual(words(row(.rest, at(22))), "Day closed")
    }

    func testSnoozeHidesOnlyTheClose() {
        XCTAssertNil(row(.close, at(19), snoozed: true))
        XCTAssertNotNil(row(.commit, at(8), snoozed: true))
        XCTAssertNotNil(row(.rest, at(22), snoozed: true))
    }
}
