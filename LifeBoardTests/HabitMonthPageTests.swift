import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Habit detail's months, the two beside each other, and the year.
final class HabitMonthPageTests: XCTestCase {
    /// Monday-first, in English. Today is Tuesday 29 December 2026.
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")
        calendar.firstWeekday = 2
        return calendar
    }()
    private var today: Date { day(12, 29) }

    func testMonthsRunFromTheHabitsFirstToToday() throws {
        let months = months(createdAt: day(8, 14))

        XCTAssertEqual(months.map(\.title), ["August 2026", "September 2026", "October 2026", "November 2026", "December 2026"])
        let december = try XCTUnwrap(months.last)
        XCTAssertEqual(december.leadingBlanks, 1, "The 1st is a Tuesday")
        XCTAssertEqual(december.days.count, 31)
        XCTAssertEqual(december.days[28].cell?.cell.isToday, true)
        XCTAssertEqual(december.days[30].mark, .future)
        XCTAssertEqual(december.weekdays, ["M", "T", "W", "T", "F", "S", "S"])
        XCTAssertEqual(months.first?.days[0].mark, .notStarted)
    }

    func testANewHabitCanStillBeFilledIn() {
        XCTAssertEqual(months(createdAt: day(12, 28)).map(\.title), ["October 2026", "November 2026", "December 2026"])
    }

    func testPagingStopsAtBothEnds() {
        let months = months(createdAt: day(11, 3))
        XCTAssertEqual(months.showing(nil)?.month, day(12, 1))
        XCTAssertNil(months.month(1, from: nil))
        XCTAssertEqual(months.month(-1, from: nil), day(11, 1))
        XCTAssertEqual(months.month(1, from: day(11, 1)), day(12, 1))
        XCTAssertNil(months.month(-1, from: day(10, 1)))
        XCTAssertNil([HabitMonthPage]().month(-1, from: nil))
    }

    func testThisMonthStandsBesideTheSameDaysOfLastMonth() throws {
        let done = (1...18).map { day(12, $0) } + (1...15).map { day(11, $0) } + [day(11, 30)]
        let comparison = try XCTUnwrap(HabitMonthComparison(months(createdAt: day(10, 1), done: done)))
        XCTAssertEqual(comparison.text(calendar: calendar), "18 days · 15 by Nov 29")
    }

    func testAHabitYoungerThanLastMonthStandsAlone() throws {
        let comparison = try XCTUnwrap(HabitMonthComparison(months(createdAt: day(11, 20), done: [day(12, 1)])))
        XCTAssertEqual(comparison.text(calendar: calendar), "1 day")
    }

    func testTheYearStartsWithTheHabitAndIsNamedInWords() {
        let year = HabitYear(months(createdAt: day(11, 20), done: [day(12, 1), day(12, 2)]))
        XCTAssertEqual(year.months.map(\.title), ["November 2026", "December 2026"])
        XCTAssertEqual(HabitYear.legend.map(\.title), ["Done", "Small", "Covered", "Day off", "Not logged"])
        XCTAssertTrue(HabitYear.spoken(year.months[1]).hasPrefix("December 2026: 2 done"), HabitYear.spoken(year.months[1]))
    }

    func testTheStreakNamesSmallAndCoveredDaysAndNeverHidesALog() {
        func refined(_ mark: HabitDayMarkKind, _ streak: HabitDayMarkKind?, off: Bool = false) -> HabitDayMarkKind {
            HabitDayRefinement.refined(mark, streak: streak, isOff: off)
        }
        XCTAssertEqual(refined(.done, .small), .small)
        XCTAssertEqual(refined(.notLogged, .covered), .covered)
        XCTAssertEqual(refined(.done, .notLogged), .done, "The reading is one log behind")
        XCTAssertEqual(refined(.notLogged, .done), .notLogged)
        // Was "not logged": the page now says what "How streaks work" says.
        XCTAssertEqual(refined(.notLogged, .dayOff), .dayOff, "Nobody was asked that day")
        XCTAssertEqual(refined(.covered, .dayOff), .dayOff, "A day off never uses a cover")
        XCTAssertEqual(refined(.openToday, .notLogged), .openToday)
        XCTAssertEqual(refined(.openToday, nil, off: true), .dayOff)
        XCTAssertEqual(refined(.done, nil, off: true), .done, "A day off that was done counts")
    }

    private func months(createdAt: Date, done: [Date] = []) -> [HabitMonthPage] {
        let row = HabitLibraryRow(
            habitID: UUID(), title: "Read", kind: .positive, trackingMode: .dailyCheckIn, lifeAreaID: nil,
            lifeAreaName: "Mind", isPaused: false, isArchived: false, currentStreak: 0, bestStreak: 0, createdAt: createdAt
        )
        return HabitDetailCalendarBuilder.buildViewState(
            row: row, marks: done.map { HabitDayMark(date: $0, state: .success) }, referenceDate: today,
            dayCount: HabitDetailCalendarBuilder.dayCount(createdAt: createdAt, now: today, calendar: calendar),
            calendar: calendar
        ).months
    }

    private func day(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
    }
}
