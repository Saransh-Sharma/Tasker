import XCTest
@testable import LifeBoard

@MainActor
final class HabitBoardPagingTests: XCTestCase {
    private let calendar = Calendar.current

    func testOldDaysIgnoreTodaysStreak() throws {
        let viewModel = loadedBoard()

        viewModel.moveWindow(byDays: -7)
        waitForHabitBoard { viewModel.boardRows.first?.cells.last?.date == self.day(7) }

        let cells = try XCTUnwrap(viewModel.boardRows.first?.cells)
        XCTAssertEqual(cells.count, 7)
        XCTAssertEqual(cells.first { $0.date == day(9) }?.state, .missed, "Today's 3-day streak does not reach back to this day")
        XCTAssertFalse(cells.contains(where: \.isToday))
        XCTAssertFalse(viewModel.aggregateDays.contains(where: \.isToday))
    }

    func testTheDayLensStaysOnToday() throws {
        let viewModel = loadedBoard()

        viewModel.moveWindow(byDays: -7)
        waitForHabitBoard { viewModel.boardRows.first?.cells.last?.date == self.day(7) }

        XCTAssertEqual(viewModel.currentRows.first?.cells.last?.date, day(0))
        XCTAssertEqual(viewModel.currentRows.first?.cells.last?.isToday, true)
    }

    func testTheScoreCardNamesAndScoresTheWeekShown() {
        let viewModel = loadedBoard()
        XCTAssertEqual(viewModel.weekScore, HabitBoardWeekScore(done: 6, due: 7))
        XCTAssertEqual(viewModel.weekScore.title, "This week")

        viewModel.moveWindow(byDays: -14)
        waitForHabitBoard { viewModel.boardRows.first?.cells.last?.date == self.day(14) }

        XCTAssertEqual(viewModel.weekScore.done, 7)
        XCTAssertEqual(viewModel.weekScore.due, 7)
        XCTAssertEqual(
            viewModel.weekScore.title,
            HabitBoardRangeTitle.text(from: day(20), to: day(14), now: Date(), calendar: calendar, locale: .current)
        )
    }

    func testPagingForwardStopsAtToday() {
        let viewModel = loadedBoard()
        XCTAssertFalse(viewModel.canMoveForward)

        viewModel.moveWindow(byDays: -7)
        XCTAssertTrue(viewModel.canMoveForward)

        viewModel.moveWindow(byDays: 7)
        viewModel.moveWindow(byDays: 7)
        XCTAssertEqual(calendar.startOfDay(for: viewModel.endingOn), day(0))
        XCTAssertFalse(viewModel.canMoveForward)
    }

    /// Done every day but the 4th and 9th before today; the stored streak is 3.
    private func loadedBoard() -> HabitBoardViewModel {
        let habitID = UUID()
        let row = HabitLibraryRow(
            habitID: habitID, title: "Read", kind: .positive, trackingMode: .dailyCheckIn, lifeAreaID: UUID(),
            lifeAreaName: "Mind", isPaused: false, isArchived: false, currentStreak: 3, bestStreak: 10
        )
        let marks = (0..<60).map { HabitDayMark(date: day($0), state: [4, 9].contains($0) ? .none : .success) }
        let viewModel = HabitBoardHistoryStub(rows: [row], marks: [habitID: marks]).makeViewModel()
        viewModel.refresh()
        waitForHabitBoard { viewModel.boardRows.first?.cells.last?.date == self.day(0) }
        return viewModel
    }

    private func day(_ daysAgo: Int) -> Date {
        calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: Date()))!
    }
}
