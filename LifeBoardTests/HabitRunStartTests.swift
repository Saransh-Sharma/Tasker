import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// A streak starts where the board does: the day the habit was made, or an
/// earlier one that was logged.
final class HabitRunStartTests: XCTestCase {
    private let calendar = Calendar.current

    func testDaysLoggedBeforeTheHabitWasMadeCount() async throws {
        let habit = HabitLoggingFixture.habit(createdAt: day(0))
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [
            // Scheduled before the first log and never answered: not part of it.
            HabitLoggingFixture.occurrence(of: habit, on: day(5), .pending),
            HabitLoggingFixture.occurrence(of: habit, on: day(3), .completed),
            HabitLoggingFixture.occurrence(of: habit, on: day(2), .completed),
            HabitLoggingFixture.occurrence(of: habit, on: day(1), .completed),
            HabitLoggingFixture.occurrence(of: habit, on: day(0), .pending),
        ])

        let loaded = try await fixture.recompute.runReader.reading(for: habit.id)
        let reading = try XCTUnwrap(loaded)
        XCTAssertEqual(reading.run.current, 3)
        XCTAssertEqual(
            reading.run.marks(last: 6, endingOn: reading.today).map(\.mark),
            [.notStarted, .notStarted, .done, .done, .done, .openToday]
        )

        _ = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HabitDefinitionRecord], Error>) in
            fixture.recompute.execute(habitIDs: [habit.id]) { continuation.resume(with: $0) }
        }
        XCTAssertEqual(fixture.habits.all.first?.streakCurrent, 3, "The stored streak agrees with the sheet")
    }

    private func day(_ daysAgo: Int) -> Date {
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: Date()))!
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
    }
}
