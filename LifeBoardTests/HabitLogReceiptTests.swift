import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// A receipt says what was saved, and Undo puts the day back as it was.
final class HabitLogReceiptTests: XCTestCase {
    private let water = HabitTargetConfig(
        target: .quantitative(value: 8, unit: "glasses"), minimumTarget: .quantitative(value: 2, unit: "glasses")
    )

    func testManualProgressUsesOnlyTheReceiptNonceEvenAfterAnUndoRetry() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pilot = RetentionPilot(directory: directory, enabled: true, consent: { true })
        pilot.begin(eligible: true, build: "12", platform: .iPhone)
        let (fixture, row) = makeFixture(config: water, today: .pending)
        let step = try await unwrap(fixture.logger.log(row, change: .add(1)))
        XCTAssertEqual(pilot.snapshot().map(\.name), [.start])
        step.recordManualCheckIn(pilot: pilot)
        XCTAssertTrue(pilot.snapshot().contains { $0.name == .dayZero })
        XCTAssertNotEqual(step.id, row.habitID)
        let retry = step.undoFailed.undoFailed
        XCTAssertNotEqual(retry.id, step.id)
        XCTAssertEqual(retry.actionID, step.id)
        pilot.undo(try XCTUnwrap(retry.actionID))
        let cleared = try await unwrap(fixture.logger.log(row, change: .set(0)))
        cleared.recordManualCheckIn(pilot: pilot)
        XCTAssertNil(cleared.actionID)
        XCTAssertEqual(pilot.snapshot().map(\.name), [.start])
    }

    func testUndoRestoresTheExactEarlierAmount() async throws {
        let (fixture, row) = makeFixture(config: water, today: .pending, amount: 3)

        let receipt = try await unwrap(fixture.logger.log(row, change: .set(8)))
        XCTAssertEqual(today(in: fixture)?.state, .completed)
        try await fixture.logger.restore(receipt.before, of: row)

        XCTAssertEqual(receipt.before.amount, 3)
        XCTAssertEqual(today(in: fixture)?.recordedValue, 3)
    }

    func testUndoRestoresASkippedDay() async throws {
        let (fixture, row) = makeFixture(today: .skipped)

        let receipt = try await unwrap(fixture.logger.log(row, change: .set(1)))
        try await fixture.logger.restore(receipt.before, of: row)

        XCTAssertEqual(today(in: fixture)?.state, .skipped)
    }

    /// Done from a widget leaves no amount. Stepping it down and undoing must
    /// bring back done, not an open day.
    func testUndoRestoresADayDoneWithoutAnAmount() async throws {
        let (fixture, row) = makeFixture(config: water, today: .completed)

        let receipt = try await unwrap(fixture.logger.log(row, change: .add(1)))
        XCTAssertEqual(today(in: fixture)?.state, .pending)
        try await fixture.logger.restore(receipt.before, of: row)

        XCTAssertEqual(today(in: fixture)?.state, .completed)
        XCTAssertNil(today(in: fixture)?.recordedValue)
    }

    func testTappingBackCanBeUndone() async throws {
        let (fixture, row) = makeFixture(today: .completed)

        let receipt = try await unwrap(fixture.logger.log(row, change: .set(0)))
        XCTAssertEqual(receipt.message, "Read marked not done")
        XCTAssertEqual(today(in: fixture)?.state, .pending)
        try await fixture.logger.restore(receipt.before, of: row)

        XCTAssertEqual(today(in: fixture)?.state, .completed)
    }

    /// The row on screen says 0 and may be stale; three days are really saved.
    func testReceiptReadsTheSavedStreak() async throws {
        let (fixture, row) = makeFixture(today: .pending, doneBefore: 2)
        XCTAssertEqual(row.currentStreak, 0)

        let receipt = try await unwrap(fixture.logger.log(row, change: .set(1)))

        XCTAssertEqual(fixture.habits.all.first?.streakCurrent, 3)
        XCTAssertEqual(receipt.message, "Read done · 3-day streak")
        XCTAssertTrue(receipt.countsNow)
    }

    func testTheFirstDayIsAStreakOfOne() async throws {
        let (fixture, row) = makeFixture(today: .pending)
        let receipt = try await unwrap(fixture.logger.log(row, change: .set(1)))
        XCTAssertEqual(receipt.message, "Read done · 1-day streak")
    }

    func testASmallDayAndAStepSayWhatTheyAre() async throws {
        let (fixture, row) = makeFixture(config: water, today: .pending, doneBefore: 1)

        let step = try await unwrap(fixture.logger.log(row, change: .add(1)))
        XCTAssertEqual(step.message, "Read · 1 of 8 glasses")
        let small = try await unwrap(fixture.logger.log(row, change: .set(2)))
        XCTAssertEqual(small.message, "Small day · 2-day streak")
        XCTAssertEqual(small.before.amount, 1)
    }

    func testASlipCountsEveryCleanDay() async throws {
        let (fixture, row) = makeFixture(kind: .negative, today: .pending, doneBefore: 4)

        let receipt = try await fixture.logger.logSlip(row)
        XCTAssertEqual(receipt.message, "Slip logged · 4 clean days in total")
        try await fixture.logger.restore(receipt.before, of: row)

        XCTAssertEqual(today(in: fixture)?.state, .pending)
    }

    func testNothingChangedMeansNoReceipt() async throws {
        let (fixture, row) = makeFixture(today: .completed)
        let receipt = try await fixture.logger.log(row, change: .set(1))
        XCTAssertNil(receipt)
    }

    // MARK: Fixture

    private func makeFixture(
        config: HabitTargetConfig? = nil,
        kind: HabitKind = .positive,
        today state: OccurrenceState,
        amount: Double? = nil,
        doneBefore: Int = 0
    ) -> (HabitLoggingFixture, HabitLibraryRow) {
        var habit = HabitLoggingFixture.habit(kind: kind, createdAt: noon(daysAgo: doneBefore))
        habit.targetConfig = config
        let past = (0..<doneBefore).map {
            HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: doneBefore - $0), .completed)
        }
        let today = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 0), state, amount: amount)
        return (
            HabitLoggingFixture(habits: [habit], occurrences: past + [today]),
            HabitLoggingReadRepository.row(for: habit)
        )
    }

    private func today(in fixture: HabitLoggingFixture) -> OccurrenceDefinition? {
        fixture.occurrences.all.first { Calendar.current.isDateInToday($0.scheduledAt) }
    }

    private func unwrap(_ receipt: HabitLogReceipt?, file: StaticString = #filePath, line: UInt = #line) throws -> HabitLogReceipt {
        try XCTUnwrap(receipt, file: file, line: line)
    }

    private func noon(daysAgo: Int) -> Date {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: Date()))!
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
    }
}
