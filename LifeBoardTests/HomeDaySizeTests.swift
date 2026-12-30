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

    private func facts(_ minutes: Double, hours: [DateInterval], busy: [DateInterval] = []) -> HomeDayFacts {
        HomeDayFacts(day: at(0), openTaskCount: 12, plannedDuration: minutes * 60, workingIntervals: hours, busy: busy)
    }

    private func line(_ minutes: Double, now: Date, hours: [DateInterval]? = nil, busy: [DateInterval] = []) -> HomeHeaderLine {
        HomeHeaderLine(
            date: "Tue, Dec 29", facts: facts(minutes, hours: hours ?? [span(at(9), at(18))], busy: busy),
            now: now, calendar: calendar
        )
    }

    // Home said when the work would be done while Plan and Make it fit said how
    // much was over. All three now say the second.
    func testOverrunSaysHowMuchIsOver() {
        // Two hours of the working day are left at 4 PM, not nine.
        let line = line(340, now: at(16))
        XCTAssertEqual(line.over, 220 * 60)
        XCTAssertEqual(line.overrunText, PlanCapacityCopy.shortOverLabel(220 * 60))
        // It has its own line; the date line never carries it.
        XCTAssertEqual(line.text, "Tue, Dec 29 · 12 planned · 5h 40m")
    }

    func testAfterMidnightTheWholeWorkingDayIsAhead() {
        XCTAssertEqual(line(600, now: at(0, 7)).over, 60 * 60, "Not \u{201C}Done by 10:10 AM\u{201D}")
    }

    func testFitsSaysNothing() {
        XCTAssertNil(line(120, now: at(16)).over)
        XCTAssertNil(line(149, now: at(16)).over, "Under 30 minutes over is noise")
        XCTAssertNotNil(line(150, now: at(16)).over)
        XCTAssertNil(line(0, now: at(23)).over)
    }

    func testEventsStillAheadTakeTime() {
        let events = [span(at(10), at(11)), span(at(17), at(18)), span(at(17, 30), at(18, 30))]
        // Only 16:00–17:00 is free.
        XCTAssertEqual(line(120, now: at(16), busy: events).over, 60 * 60)
    }

    func testNoHoursSetMeansTheDayRunsToMidnight() {
        XCTAssertNil(line(60, now: at(20), hours: []).over)
        // Four hours fit before midnight; the other two are what is over.
        XCTAssertEqual(line(360, now: at(20), hours: []).over, 2 * 3_600)
    }
}
