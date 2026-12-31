import XCTest
@testable import LifeBoard

/// "Not done" means nothing logged, not done with the amount still there.
final class HabitResetAmountTests: XCTestCase {
    private let habit = HabitLoggingFixture.habit(target: .quantitative(value: 8, unit: "glasses"), createdAt: Date())

    func testResetClearsTheAmount() async throws {
        let done = HabitLoggingFixture.occurrence(of: habit, on: Date(), .completed, amount: 8)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [done])

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            fixture.reset.execute(habitID: habit.id) { continuation.resume(with: $0) }
        }

        XCTAssertEqual(fixture.occurrences.all.first?.state, .pending)
        XCTAssertNil(fixture.occurrences.all.first?.recordedValue)
    }

    func testFallingBelowTheTargetKeepsWhatIsLeft() async throws {
        let done = HabitLoggingFixture.occurrence(of: habit, on: Date(), .completed, amount: 8)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [done])

        _ = try await fixture.logAmount.execute(habitID: habit.id, change: .add(-3))

        XCTAssertEqual(fixture.occurrences.all.first?.state, .pending)
        XCTAssertEqual(fixture.occurrences.all.first?.recordedValue, 5)
    }
}
