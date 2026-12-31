import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// What tapping a day on habit detail offers, and what each answer saves.
final class HabitDayMenuTests: XCTestCase {
    private let read = HabitTargetConfig(target: .timed(seconds: 1_200), minimumTarget: .timed(seconds: 600))
    private let water = HabitTargetConfig(target: .quantitative(value: 8, unit: "glasses"))

    func testAmountHabitOffersSmall() {
        XCTAssertEqual(options(read), [.done, .small, .skipped, .notDone])
        XCTAssertEqual(options(water), [.done, .small, .skipped, .notDone], "Half of it, without a small version")
        XCTAssertEqual(HabitDayOption.smallAmount(for: read, isToday: false), 600)
        XCTAssertEqual(HabitDayOption.smallAmount(for: water, isToday: false), 4)
    }

    func testTodayOffersSmallOnlyWithASmallVersion() {
        XCTAssertEqual(options(read, isToday: true), [.done, .small, .skipped, .notDone])
        XCTAssertEqual(options(water, isToday: true), [.done, .skipped, .notDone])
    }

    func testCheckInHabitHasNothingSmall() {
        XCTAssertEqual(options(HabitTargetConfig(target: .binary)), [.done, .skipped, .notDone])
        XCTAssertEqual(options(nil), [.done, .skipped, .notDone])
        XCTAssertEqual(options(HabitTargetConfig(target: .quota(count: 3, period: .week))), [.done, .skipped, .notDone])
    }

    func testQuitHabitsOfferCleanAndSlip() {
        XCTAssertEqual(options(nil, kind: .negative), [.clean, .slip, .skipped, .notDone])
        XCTAssertEqual(options(nil, kind: .negative, mode: .lapseOnly), [.clean, .slip])
        XCTAssertEqual(options(nil, kind: .negative, mode: .lapseOnly, isToday: true), [.slip, .notDone])
        XCTAssertEqual(HabitDayOption.notDone.title(for: .negative), "Not logged")
    }

    func testTheCurrentAnswerIsMarked() {
        XCTAssertTrue(HabitDayOption.small.isCurrent(state: .success, mark: .small))
        XCTAssertFalse(HabitDayOption.done.isCurrent(state: .success, mark: .small))
        XCTAssertTrue(HabitDayOption.notDone.isCurrent(state: .empty, mark: .covered))
        XCTAssertTrue(HabitDayOption.skipped.isCurrent(state: .skipped, mark: .dayOff))
    }

    func testSmallOnAnEarlierDayCountsAndCanBeUndone() async throws {
        let (fixture, row, yesterday) = makeFixture(water)

        let saved = try await fixture.logger.set(.small, of: row, on: yesterday)
        let receipt = try XCTUnwrap(saved)

        let stored = try XCTUnwrap(fixture.occurrences.all.first)
        XCTAssertEqual(stored.state, .completed)
        XCTAssertEqual(stored.recordedValue, 4)
        let habit = try XCTUnwrap(fixture.habits.all.first)
        let days = HabitRunBuilder.days(
            for: habit, occurrences: [stored], policy: nil, referenceDate: Date(), calendar: .current
        )
        XCTAssertEqual(days.map(\.day), [.small])
        XCTAssertTrue(receipt.message.hasSuffix(" · Small"), receipt.message)

        try await fixture.logger.restore(receipt.before, of: row)
        XCTAssertEqual(fixture.occurrences.all.first?.state, .pending)
        XCTAssertNil(fixture.occurrences.all.first?.recordedValue)
    }

    func testEachAnswerIsSaved() async throws {
        let (fixture, row, yesterday) = makeFixture(nil)

        _ = try await fixture.logger.set(.done, of: row, on: yesterday)
        XCTAssertEqual(fixture.occurrences.all.first?.state, .completed)
        _ = try await fixture.logger.set(.skipped, of: row, on: yesterday)
        XCTAssertEqual(fixture.occurrences.all.first?.state, .skipped)
        _ = try await fixture.logger.set(.notDone, of: row, on: yesterday)
        XCTAssertEqual(fixture.occurrences.all.first?.state, .pending)
        let again = try await fixture.logger.set(.notDone, of: row, on: yesterday)
        XCTAssertNil(again, "Nothing changed, so there is no receipt")
    }

    private func options(
        _ config: HabitTargetConfig?, kind: HabitKind = .positive, mode: HabitTrackingMode = .dailyCheckIn,
        isToday: Bool = false
    ) -> [HabitDayOption] {
        HabitDayOption.options(for: HabitLibraryRow(
            habitID: UUID(), title: "Read", kind: kind, trackingMode: mode, lifeAreaID: nil, lifeAreaName: "Mind",
            isPaused: false, isArchived: false, currentStreak: 0, bestStreak: 0, targetConfig: config
        ), isToday: isToday)
    }

    private func makeFixture(_ config: HabitTargetConfig?) -> (HabitLoggingFixture, HabitLibraryRow, Date) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        var habit = HabitLoggingFixture.habit(createdAt: yesterday)
        habit.targetConfig = config
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: yesterday)!
        let fixture = HabitLoggingFixture(
            habits: [habit], occurrences: [HabitLoggingFixture.occurrence(of: habit, on: noon, .pending)]
        )
        return (fixture, HabitLoggingReadRepository.row(for: habit), yesterday)
    }
}
