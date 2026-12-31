import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// "How streaks work", habit detail and the board read one day the same way.
///
/// A new habit filled in for the last three weeks: two days done, one left
/// empty, over and over. The empty days were recorded after they were over, so
/// nobody was asked, and the streak rule skips them. Detail and the board drew
/// them as covers.
final class HabitDayStatesAgreeTests: XCTestCase {
    private let calendar = Calendar.current
    private let gaps: Set<Int> = [19, 16, 13, 10, 7, 4, 1]

    func testDaysNobodyWasAskedAboutAreOffEverywhere() async throws {
        let (row, reading) = try await filledInHabit()
        let sheet = reading.run.marks(last: 30, endingOn: reading.today).map(\.mark)
        XCTAssertEqual(sheet.filter { $0 == .dayOff }.count, 7)
        XCTAssertFalse(sheet.contains(.covered))

        let detail = HabitDetailCalendarBuilder.buildViewState(
            row: row, marks: marks, referenceDate: Date(), dayCount: 30, streak: reading, calendar: calendar
        ).weeks.flatMap(\.cells).filter { $0.mark != .future }.suffix(30).map(\.mark)
        XCTAssertEqual(Array(detail), sheet)

        let window = HabitBoardWindow(endingOn: Date(), now: Date(), calendar: calendar)
        let board = HabitBoardPresentationBuilder.row(for: row, marks: marks, window: window, dayCount: 30, calendar: calendar)
        XCTAssertEqual(board.cells.filter { $0.markKind(calendar: calendar) == .covered }.count, 7, "The board alone guesses covers")
        let judged = board.reading(reading, today: window.today, calendar: calendar)
        XCTAssertEqual(judged.cells.map { $0.markKind(calendar: calendar) }, sheet)
    }

    /// 15 days done, 7 off, 0 missed: no cover was ever used, so 2 are left.
    func testSkippedDaysUseNoCover() async throws {
        let (_, reading) = try await filledInHabit()
        XCTAssertEqual(reading.run.current, 15)
        XCTAssertEqual(reading.run.covered, [])
        XCTAssertEqual(reading.run.events, [])
        XCTAssertEqual(HabitStreakLines.summary(reading), "15-day streak · 2 covers left")
    }

    /// The same three weeks when each empty day was really asked about: two
    /// covers go at once, two earned ones go later, and the streak ends between.
    func testMissedDaysDoUseCovers() {
        let run = HabitRun.daily((0...21).reversed().map { .init(number: 100 - $0, day: gaps.contains($0) ? .notDone : .done) })
        XCTAssertEqual(run.covered, [81, 84, 90, 99])
        XCTAssertEqual(run.current, 3)
        XCTAssertEqual(run.coversLeft, 0)
    }

    func testTheLegendNamesOnlyTheMarksShown() async throws {
        let (_, reading) = try await filledInHabit()
        XCTAssertEqual(HabitStreakLines.legend(reading).map(\.title), ["Done", "Day off"])
        XCTAssertEqual(HabitDayMarkKind.legend(for: [.future, .notStarted]), [])
        XCTAssertFalse(HabitBoardLegend.kinds.contains(.future), "The board has no day still to come")
        XCTAssertFalse(HabitBoardLegend.kinds.contains(.notStarted))
    }

    // MARK: Fixture

    private var marks: [HabitDayMark] {
        (0...21).map { HabitDayMark(date: calendar.startOfDay(for: noon($0)), state: gaps.contains($0) ? .none : .success) }
    }

    private func filledInHabit() async throws -> (HabitLibraryRow, HabitStreakReading) {
        let habit = HabitLoggingFixture.habit(createdAt: noon(0))
        let occurrences = (0...21).map { daysAgo -> OccurrenceDefinition in
            var day = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo), gaps.contains(daysAgo) ? .pending : .completed)
            day.createdAt = noon(0)
            return day
        }
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: occurrences)
        let loaded = try await fixture.recompute.runReader.reading(for: habit.id)
        let reading = try XCTUnwrap(loaded)
        let row = HabitLibraryRow(
            habitID: habit.id, title: "Walk", kind: .positive, trackingMode: .dailyCheckIn, lifeAreaID: nil,
            lifeAreaName: "Health", isPaused: false, isArchived: false, currentStreak: reading.run.current,
            bestStreak: reading.run.best, createdAt: habit.createdAt
        )
        return (row, reading)
    }

    private func noon(_ daysAgo: Int) -> Date {
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: Date()))!
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
    }
}
