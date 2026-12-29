import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Rows keep their place while the board is open, whatever a log does to a
/// streak.
@MainActor
final class HabitBoardStableOrderTests: XCTestCase {
    func testALogDoesNotMoveItsRow() async {
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        var first = HabitLoggingFixture.habit(createdAt: yesterday)
        first.title = "A first"
        var second = HabitLoggingFixture.habit(createdAt: yesterday)
        second.title = "B second"
        let fixture = HabitLoggingFixture(habits: [first, second], occurrences: [
            HabitLoggingFixture.occurrence(of: first, on: Date(), .pending),
            HabitLoggingFixture.occurrence(of: second, on: Date(), .pending)
        ])
        let repository = HabitLoggingReadRepository(fixture)
        let viewModel = HabitBoardViewModel(
            getHabitLibraryUseCase: GetHabitLibraryUseCase(readRepository: repository),
            getHabitHistoryUseCase: GetHabitHistoryUseCase(readRepository: repository),
            resolveHabitOccurrenceUseCase: fixture.resolve,
            logHabitAmountUseCase: fixture.logAmount,
            resetHabitOccurrenceUseCase: fixture.reset
        )
        viewModel.loadIfNeeded()
        await settle { viewModel.boardRows.count == 2 }
        XCTAssertEqual(viewModel.boardRows.map(\.title), ["A first", "B second"])

        let saved = await viewModel.log(habitID: second.id, change: .set(1))
        XCTAssertTrue(saved)
        await settle { viewModel.boardRows.last?.currentStreak == 1 }

        XCTAssertEqual(viewModel.boardRows.map(\.title), ["A first", "B second"])
        XCTAssertEqual(viewModel.currentRows.map(\.title), ["A first", "B second"])
    }

    private func settle(until condition: () -> Bool) async {
        for _ in 0..<100 where condition() == false {
            try? await _Concurrency.Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition())
    }
}
