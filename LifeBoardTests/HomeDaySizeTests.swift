import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class HomeDaySizeTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: hour, minute: minute))!
    }

    private func span(_ from: Date, _ to: Date) -> DateInterval { DateInterval(start: from, end: to) }

    private func finish(_ minutes: Double, now: Date, busy: [DateInterval] = []) -> Date? {
        HomeDaySize.finish(
            work: minutes * 60, workingIntervals: [span(at(9), at(18))], busy: busy, now: now, calendar: calendar
        )
    }

    func testOverrunGivesFinishTime() throws {
        // Two hours of the working day are left at 4 PM, not nine.
        let finish = try XCTUnwrap(finish(340, now: at(16)))
        XCTAssertEqual(finish, at(21, 40))

        let line = HomeHeaderLine(date: "Tue, Dec 29", taskCount: 12, planned: 340 * 60, finish: finish, now: at(16), calendar: calendar)
        // The formatter may use a narrow space before PM.
        let text = line.text.replacingOccurrences(of: "\u{202F}", with: " ")
        XCTAssertEqual(text, "Tue, Dec 29 · 12 tasks · 5h 40m · done by 9:40 PM")
    }

    func testFitsShowsNoFinishTime() {
        XCTAssertNil(finish(120, now: at(16)))
        XCTAssertNil(finish(149, now: at(16)), "Under 30 minutes over is noise")
        XCTAssertNotNil(finish(150, now: at(16)))
        XCTAssertNil(finish(0, now: at(23)))
    }

    func testWorkIsLaidAroundEventsStillAhead() {
        let events = [span(at(10), at(11)), span(at(17), at(18)), span(at(17, 30), at(18, 30))]
        // 16:00–17:00 is free, then the two overlapping events run to 18:30.
        XCTAssertEqual(finish(120, now: at(16), busy: events), at(19, 30))
    }

    func testNoHoursSetMeansTheDayRunsToMidnight() {
        XCTAssertNil(HomeDaySize.finish(work: 3_600, workingIntervals: [], busy: [], now: at(20), calendar: calendar))
        let late = HomeDaySize.finish(work: 6 * 3_600, workingIntervals: [], busy: [], now: at(20), calendar: calendar)
        XCTAssertEqual(
            HomeHeaderLine(date: "Tue", planned: 6 * 3_600, finish: late, now: at(20), calendar: calendar).text,
            "Tue · 6h · done after midnight"
        )
    }
}
