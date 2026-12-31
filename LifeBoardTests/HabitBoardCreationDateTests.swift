import XCTest
@testable import LifeBoard

/// A habit is never due on a day it did not exist.
final class HabitBoardCreationDateTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    func testFirstDayHasSixBeforeStartDatesAndOneOpenDay() {
        let week = cells(created: day(7), marks: [])
        let kinds = week.map { $0.markKind(now: day(7), calendar: calendar) }
        XCTAssertEqual(kinds, [.notStarted, .notStarted, .notStarted, .notStarted, .notStarted, .notStarted, .openToday])
        let formatter = Date.FormatStyle(date: .complete, time: .omitted, timeZone: calendar.timeZone)
        XCTAssertEqual(Set(week.map { $0.date.formatted(formatter) }).count, 7)
        XCTAssertEqual(score([row(week)]), HabitBoardWeekScore(done: 0, due: 1))
    }

    func testDaysBeforeCreationAreNotDue() {
        let cells = cells(created: day(5, hour: 18), marks: [mark(5, .none), mark(6, .none)])

        XCTAssertEqual(cells.prefix(4).map(\.state), Array(repeating: .future, count: 4))
        XCTAssertEqual(cells.suffix(3).map(\.state), [.missed, .missed, .todayPending])
    }

    func testADayLoggedBeforeCreationStillShows() {
        let cells = cells(created: day(5), marks: [mark(2, .success), mark(3, .none)])

        // The habit began on the first day logged, so a gap after it is a day
        // not logged. It was drawn as a day still to come.
        XCTAssertEqual(cells[0].state, .future)
        XCTAssertEqual(cells[1].state, .done(depth: 1))
        XCTAssertEqual(cells[2].state, .missed)
    }

    func testWithoutACreationDateNothingChanges() {
        XCTAssertFalse(cells(created: nil, marks: []).contains { $0.state == .future })
    }

    func testWeekScoreCountsFromCreation() {
        let new = row(cells(created: day(7), marks: []))
        XCTAssertEqual(score([new]), HabitBoardWeekScore(done: 0, due: 1))

        // Two days old: a goal of three can only ask for two so far.
        let goal = HabitPeriodGoal(HabitTargetConfig(target: .quota(count: 3, period: .week)))!
        let weekly = row(cells(created: day(6), marks: [mark(6, .success)], goal: goal))
        XCTAssertEqual(score([weekly], goals: [weekly.habitID: goal]), HabitBoardWeekScore(done: 1, due: 2))
    }

    func testDetailLeavesEarlierDaysOutOfTheRate() {
        let habit = HabitLibraryRow(
            habitID: UUID(), title: "Read", kind: .positive, trackingMode: .dailyCheckIn, lifeAreaID: UUID(),
            lifeAreaName: "Mind", isPaused: false, isArchived: false, currentStreak: 1, bestStreak: 1, createdAt: day(6)
        )
        let state = HabitDetailCalendarBuilder.buildViewState(
            row: habit, marks: [mark(6, .success)], referenceDate: day(7), dayCount: 7, calendar: calendar
        )
        XCTAssertEqual(state.summaryMetrics.scheduledElapsedCount, 2)
        XCTAssertEqual(state.summaryMetrics.totalCount, 1)
    }

    /// Saturday 1 to Friday 7 August 2026; the 7th is today.
    private func cells(created: Date?, marks: [HabitDayMark], goal: HabitPeriodGoal? = nil) -> [HabitBoardCell] {
        HabitBoardPresentationBuilder.buildCells(
            marks: marks, cadence: .daily(), referenceDate: day(7), dayCount: 7,
            periodGoal: goal, createdAt: created, calendar: calendar
        )
    }

    private func row(_ cells: [HabitBoardCell]) -> HabitBoardRowPresentation {
        HabitBoardRowPresentation(
            habitID: UUID(), title: "Read", iconSymbolName: "book", accentHex: nil, colorFamily: .green,
            currentStreak: 0, bestStreak: 0, cells: cells,
            metrics: HabitBoardPresentationBuilder.metrics(for: cells, currentStreak: 0, bestStreak: 0)
        )
    }

    private func score(_ rows: [HabitBoardRowPresentation], goals: [UUID: HabitPeriodGoal] = [:]) -> HabitBoardWeekScore {
        HabitBoardPresentationBuilder.weekScore(rows: rows, goals: goals, today: day(7), calendar: calendar)
    }

    private func mark(_ number: Int, _ state: HabitDayState) -> HabitDayMark { HabitDayMark(date: day(number), state: state) }

    private func day(_ number: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 8, day: number, hour: hour))!
    }
}
