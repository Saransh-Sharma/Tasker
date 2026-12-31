import LifeBoardContracts
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// One day, one mark: every older day type reads into the same seven states.
final class HabitDayMarkStateTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    func testSevenStates() {
        typealias Mark = HabitDayMarkKind
        XCTAssertEqual(Mark(logged: .success, isDue: true, position: .past), .done)
        XCTAssertEqual(Mark(logged: .success, isDue: true, position: .today, isSmall: true), .small)
        XCTAssertEqual(Mark(logged: .none, isDue: true, position: .past, isCovered: true), .covered)
        XCTAssertEqual(Mark(logged: .skipped, isDue: true, position: .past), .dayOff)
        XCTAssertEqual(Mark(logged: .none, isDue: false, position: .today), .dayOff)
        XCTAssertEqual(Mark(logged: .none, isDue: true, position: .today), .openToday)
        XCTAssertEqual(Mark(logged: .none, isDue: true, position: .past), .notLogged)
        XCTAssertEqual(Mark(logged: .failure, isDue: true, position: .today), .notLogged)
        XCTAssertEqual(Mark(logged: .none, isDue: true, position: .future), .future)
        XCTAssertEqual(Mark(logged: .none, isDue: true, position: .past, hasStarted: false), .notStarted)
        XCTAssertEqual(Mark(logged: .success, isDue: true, position: .past, hasStarted: false), .done, "A day logged back then still shows")
    }

    func testVoiceOverNamesEachState() {
        XCTAssertEqual(
            [HabitDayMarkKind.done, .small, .covered, .dayOff, .openToday, .notLogged, .future].map(\.accessibilityText),
            ["Done", "Small version, counts", "Covered, streak kept", "Day off", "Open today", "Not logged", "Upcoming"]
        )
    }

    func testBoardCells() {
        func mark(_ state: HabitBoardCellState, isPast: Bool = true, isSmall: Bool = false) -> HabitDayMarkKind {
            HabitDayMarkKind(board: state, isPast: isPast, isSmall: isSmall)
        }
        XCTAssertEqual(mark(.done(depth: 3)), .done)
        XCTAssertEqual(mark(.done(depth: 3), isSmall: true), .small)
        XCTAssertEqual(mark(.missed), .notLogged)
        XCTAssertEqual(mark(.bridge(kind: .single, source: .covered)), .covered)
        XCTAssertEqual(mark(.bridge(kind: .single, source: .skipped)), .dayOff, "Covered and skipped no longer share a tile")
        XCTAssertEqual(mark(.bridge(kind: .middle, source: .notScheduled)), .dayOff)
        XCTAssertEqual(mark(.todayPending, isPast: false), .openToday)
        XCTAssertEqual(mark(.future, isPast: false), .future)
        XCTAssertEqual(mark(.future, isPast: true), .notStarted)
    }

    func testRunDays() {
        XCTAssertEqual(HabitDayMarkKind(run: .done), .done)
        XCTAssertEqual(HabitDayMarkKind(run: .small), .small)
        XCTAssertEqual(HabitDayMarkKind(run: .notDone), .notLogged)
        XCTAssertEqual(HabitDayMarkKind(run: .notDone, isCovered: true), .covered)
        XCTAssertEqual(HabitDayMarkKind(run: .off), .dayOff)
        XCTAssertEqual(HabitDayMarkKind(run: .pending), .openToday)
    }

    func testWidgetDays() {
        func mark(_ state: TaskListWidgetHabitDayState, isToday: Bool = false) -> HabitDayMarkKind {
            HabitDayMarkKind(widget: state, isToday: isToday)
        }
        XCTAssertEqual(mark(.success), .done)
        XCTAssertEqual(mark(.failure), .notLogged)
        XCTAssertEqual(mark(.skipped), .dayOff)
        XCTAssertEqual(mark(.none), .notLogged)
        XCTAssertEqual(mark(.none, isToday: true), .openToday)
        XCTAssertEqual(mark(.future), .future)
    }

    /// Detail reads its marks from the board's cells, so a covered day says so
    /// on both screens.
    func testDetailAgreesWithTheBoard() {
        let row = HabitLibraryRow(
            habitID: UUID(), title: "Read", kind: .positive, trackingMode: .dailyCheckIn, lifeAreaID: UUID(),
            lifeAreaName: "Mind", isPaused: false, isArchived: false, currentStreak: 3, bestStreak: 3, createdAt: day(2)
        )
        let state = HabitDetailCalendarBuilder.buildViewState(
            row: row,
            marks: [mark(2, .success), mark(3, .success), mark(5, .success), mark(6, .skipped)],
            referenceDate: day(7), dayCount: 7, calendar: calendar
        )
        let cells = Dictionary(uniqueKeysWithValues: state.weeks.flatMap(\.cells).map { ($0.cell.date, $0) })

        XCTAssertEqual((1...8).map { cells[day($0)]?.mark }, [
            .notStarted, .done, .done, .covered, .done, .dayOff, .openToday, .future
        ])
        XCTAssertEqual(cells[day(4)]?.accessibilityValue, "Covered, streak kept")
    }

    func testAGapAfterTheFirstLogIsNotLogged() {
        let cells = HabitBoardPresentationBuilder.buildCells(
            marks: [mark(2, .success), mark(4, .success)], cadence: .daily(), referenceDate: day(6), dayCount: 6,
            createdAt: day(6), calendar: calendar
        )
        XCTAssertEqual(cells.map { $0.markKind(now: day(6), calendar: calendar) }, [
            .notStarted, .done, .notLogged, .done, .notLogged, .openToday
        ])
    }

    func testTheLinePassesThroughCoversAndStopsAtADayNotLogged() {
        let lines = HabitDayLine.lines(through: [.done, .covered, .small, .notLogged, .done, .dayOff, .openToday])
        XCTAssertEqual(lines, [
            .init(leading: false, trailing: true),
            .init(leading: true, trailing: true),
            .init(leading: true, trailing: false),
            .none, .none, .none, .none
        ])
        XCTAssertTrue(HabitDayLine.lines(through: []).isEmpty)
    }

    /// Saturday 1 August 2026 onwards.
    private func day(_ number: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 8, day: number))!
    }

    private func mark(_ number: Int, _ state: HabitDayState) -> HabitDayMark { HabitDayMark(date: day(number), state: state) }
}
