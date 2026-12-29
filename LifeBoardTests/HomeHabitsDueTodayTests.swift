import XCTest
@testable import LifeBoard

/// "Habits today" asks only for what is due today.
final class HomeHabitsDueTodayTests: XCTestCase {
    func testNotDueHabitsAreCountedApart() {
        let pending = row(.todayPending)
        let done = row(.done(depth: 1))
        let skipped = row(.bridge(kind: .single, source: .skipped))
        let slipped = row(.missed)
        let resting = row(.bridge(kind: .single, source: .notScheduled))

        let split = HomeHabitsTodayOrder.split([pending, resting, done, skipped, slipped])

        XCTAssertEqual(split.due.map(\.habitID), [pending, done, skipped, slipped].map(\.habitID))
        XCTAssertEqual(split.notDue.map(\.habitID), [resting.habitID])
    }

    func testAHabitThatOnlyRecordsSlipsIsAlwaysDue() {
        let quit = row(.bridge(kind: .single, source: .notScheduled))
        let split = HomeHabitsTodayOrder.split([quit]) { $0 == quit.habitID }
        XCTAssertEqual(split.due.map(\.habitID), [quit.habitID])
        XCTAssertTrue(split.notDue.isEmpty)
    }

    func testRowsWithoutTodayAreInNeitherList() {
        let split = HomeHabitsTodayOrder.split([row(.future), row(.todayPending, isToday: false)])
        XCTAssertTrue(split.due.isEmpty)
        XCTAssertTrue(split.notDue.isEmpty)
    }

    func testOnlyASkippedDayCountsAsSkipped() {
        XCTAssertTrue(row(.bridge(kind: .single, source: .skipped)).isSkippedToday)
        XCTAssertFalse(row(.bridge(kind: .single, source: .notScheduled)).isSkippedToday)
        XCTAssertFalse(row(.todayPending).isSkippedToday)
    }

    private func row(_ state: HabitBoardCellState, isToday: Bool = true) -> HabitBoardRowPresentation {
        let cells = [HabitBoardCell(date: Date(timeIntervalSinceReferenceDate: 0), state: state, isToday: isToday, isWeekend: false)]
        return HabitBoardRowPresentation(
            habitID: UUID(), title: "Stretch", iconSymbolName: "figure.walk", accentHex: nil, colorFamily: .green,
            currentStreak: 0, bestStreak: 0, cells: cells,
            metrics: HabitBoardPresentationBuilder.metrics(for: cells, currentStreak: 0, bestStreak: 0)
        )
    }
}
