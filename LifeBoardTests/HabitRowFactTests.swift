import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Every habit row says one thing, and a tap that takes back says so.
final class HabitRowFactTests: XCTestCase {
    func testARowWithNothingLoggedSaysItsSchedule() {
        var threeAWeek = HabitTargetConfig()
        threeAWeek.setPeriodGoal(count: 3, period: .week)
        XCTAssertEqual(HabitFact.schedule(cadence: .daily(), config: nil), "Every day")
        XCTAssertEqual(HabitFact.schedule(cadence: .daily(), config: threeAWeek), "3 a week")
        XCTAssertEqual(HabitFact.schedule(cadence: .interval(days: 3), config: nil), "Every 3 days")
        XCTAssertEqual(HabitFact.schedule(cadence: .weekly(daysOfWeek: [2, 3, 4, 5, 6]), config: nil), "Weekdays")
    }

    @MainActor
    func testTheBoardHandsTheRowItsSchedule() throws {
        let row = HabitLibraryRow(
            habitID: UUID(), title: "Read", kind: .positive, trackingMode: .dailyCheckIn, lifeAreaID: nil,
            lifeAreaName: "Mind", isPaused: false, isArchived: false, currentStreak: 0, bestStreak: 0
        )
        let viewModel = HabitBoardHistoryStub(rows: [row]).makeViewModel()
        viewModel.refresh()
        waitForHabitBoard { viewModel.currentRows.isEmpty == false }
        XCTAssertEqual(viewModel.ringModel(for: try XCTUnwrap(viewModel.currentRows.first)).schedule, "Every day")
    }

    /// At 8 of 8 a tap takes the last glass back. It is never silent.
    func testATapAtTheTargetNamesTheNewAmountAndCanBeUndone() async throws {
        let target = HabitTarget.quantitative(value: 8, unit: "glasses")
        let habit = HabitLoggingFixture.habit(target: target, createdAt: Date())
        let fixture = HabitLoggingFixture(
            habits: [habit], occurrences: [HabitLoggingFixture.occurrence(of: habit, on: Date(), .completed, amount: 8)]
        )
        let row = HabitLoggingReadRepository.row(for: habit)
        let step = HabitAmountRule.step(for: target)
        let tap = HabitRingGesture.result(.tap, on: .init(saved: 8, target: 8, step: step))

        let saved = try await fixture.logger.log(row, change: try XCTUnwrap(tap.change))
        let receipt = try XCTUnwrap(saved)
        XCTAssertEqual(receipt.message, "Read · 7 of 8 glasses")
        XCTAssertFalse(receipt.countsNow)

        try await fixture.logger.restore(receipt.before, of: row)
        XCTAssertEqual(fixture.occurrences.all.first?.recordedValue, 8)
        XCTAssertEqual(fixture.occurrences.all.first?.state, .completed)
    }
}
