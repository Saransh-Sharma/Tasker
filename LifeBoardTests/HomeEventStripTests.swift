import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class HomeEventStripTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: hour, minute: minute))!
    }

    private func event(
        _ id: String, _ hour: Int, minutes: Double = 30, source: PlanningFixedCommitment.Source = .externalCalendar
    ) -> PlanningFixedCommitment {
        .init(id: id, title: id, startAt: at(hour), endAt: at(hour).addingTimeInterval(minutes * 60), source: source)
    }

    private func build(_ events: [PlanningFixedCommitment], excluding id: String? = nil) -> HomeEventStripModel {
        HomeEventStripModel.build(commitments: events, now: at(12, 10), excludedID: id, calendar: calendar)
    }

    func testPastDimmedAndOverflowCounted() {
        let some = build([event("late", 15), event("early", 9), event("now", 12)])
        XCTAssertEqual(some.rows.map(\.id), ["early", "now", "late"])
        XCTAssertEqual(some.rows.map(\.isPast), [true, false, false])
        XCTAssertEqual(some.rows.map(\.isHappeningNow), [false, true, false])
        XCTAssertEqual(some.moreCount, 0)

        let many = build([event("past", 9)] + (13...17).map { event("e\($0)", $0) })
        XCTAssertEqual(many.rows.map(\.id), ["e13", "e14", "e15"], "What is ahead takes the places first")
        XCTAssertEqual(many.moreCount, 2)
    }

    func testNothingAheadDrawsNothing() {
        XCTAssertEqual(build([]), .init())
        XCTAssertEqual(build([event("past", 9)]), .init())
    }

    func testBackdropsBlocksAndTheNowCardsEventAreLeftOut() {
        let events = [
            event("four", 13, minutes: 240), event("longer", 13, minutes: 241),
            event("block", 14, source: .internalBlock), event("hero", 15)
        ]
        XCTAssertEqual(build(events, excluding: "hero").rows.map(\.id), ["four"])
    }
}
