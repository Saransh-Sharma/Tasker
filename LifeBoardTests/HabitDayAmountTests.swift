import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// "3 a week" and "20 minutes" are kept apart.
final class HabitDayAmountTests: XCTestCase {
    private let twentyMinutesThreeAWeek = HabitTargetConfig(
        target: .quota(count: 3, period: .week),
        perDay: HabitDayAmount(target: .timed(seconds: 1_200), small: .timed(seconds: 300))
    )
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        calendar.firstWeekday = 2
        return calendar
    }()
    /// Sunday 9 August 2026, the last day of a Monday-first week.
    private var today: Date { calendar.date(from: DateComponents(year: 2026, month: 8, day: 9, hour: 12))! }

    func testWeeklyGoalCanHoldTwentyMinutesWithASmallVersion() throws {
        var habit = HabitLoggingFixture.habit(createdAt: today)
        habit.targetConfig = twentyMinutesThreeAWeek
        let config = try XCTUnwrap(habit.targetConfig, "It survives the store")
        XCTAssertEqual(config, twentyMinutesThreeAWeek)
        XCTAssertNil(HabitTargetValidator.validate(config))

        // The period reads the goal.
        XCTAssertEqual(HabitPeriodGoal(config)?.count, 3)
        XCTAssertEqual(HabitPeriodGoal(config)?.period, .week)
        // The day reads its own amount, and counts from the small version.
        XCTAssertEqual(HabitAmountRule.target(for: config.effectiveTarget), 1_200)
        XCTAssertEqual(HabitAmountRule.countingAmount(for: config), 300)

        // An older version still finds the plain weekly goal in the columns.
        XCTAssertEqual(habit.quotaTargetCount, 3)
        XCTAssertEqual(habit.quotaPeriodRaw, "week")
        XCTAssertNil(habit.timedTargetSeconds)
        XCTAssertNil(habit.minimumTargetData)
    }

    func testLoggingTheSmallVersionShowsUpForTheWeek() async throws {
        let now = Date()
        var habit = HabitLoggingFixture.habit(createdAt: now)
        habit.targetConfig = twentyMinutesThreeAWeek
        let occurrence = HabitLoggingFixture.occurrence(of: habit, on: now, .pending)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [occurrence])

        let receipt = try await fixture.logAmount.execute(habitID: habit.id, change: .set(300), on: now)

        XCTAssertEqual(receipt.target, 1_200, "The ring fills to the whole amount")
        XCTAssertTrue(receipt.resolvedNow)
        XCTAssertEqual(fixture.occurrences.all.first?.state, .completed)
    }

    func testOldPayloadDecodesWithoutPerDay() throws {
        let old = Data(#"{"notes":"Outside","target":{"quota":{"count":3,"period":"week"}}}"#.utf8)
        let config = try JSONDecoder().decode(HabitTargetConfig.self, from: old)
        XCTAssertNil(config.perDay)
        XCTAssertEqual(config, HabitTargetConfig(notes: "Outside", target: .quota(count: 3, period: .week)))
        XCTAssertEqual(config.effectiveTarget, .quota(count: 3, period: .week))

        // Nothing new is written for a habit without a day amount.
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any]
        XCTAssertEqual(written.map { Set($0.keys) }, ["notes", "target"])
    }

    /// What an app version that does not know `perDay` reads from new data.
    func testAnOlderVersionReadsTheSameGoal() throws {
        struct OlderConfig: Decodable {
            var target: HabitTarget?
            var minimumTarget: HabitTarget?
        }
        let read = try JSONDecoder().decode(OlderConfig.self, from: JSONEncoder().encode(twentyMinutesThreeAWeek))
        XCTAssertEqual(read.target, .quota(count: 3, period: .week))
        XCTAssertNil(read.minimumTarget)
    }

    func testStreakIsUnchangedForExistingHabits() {
        // Mon, Wed and Fri for three weeks.
        let done = [2, 4, 6, 9, 11, 13, 16, 18, 20]
        let weekly = HabitTargetConfig(target: .quota(count: 3, period: .week))
        XCTAssertEqual(streak(weekly, done: done), 9)
        // Adding a day amount changes no count, small days included.
        XCTAssertEqual(streak(twentyMinutesThreeAWeek, done: done, amount: 300), 9)
        XCTAssertEqual(streak(twentyMinutesThreeAWeek, done: done), 9)

        // A daily amount with a small version, stored the way it always was.
        let daily = HabitTargetConfig(target: .timed(seconds: 1_200), minimumTarget: .timed(seconds: 300))
        XCTAssertEqual(streak(daily, done: Array(0..<9), amount: 300), 9)
        XCTAssertEqual(streak(nil, done: Array(0..<9)), 9)
    }

    func testADayAmountMustFitInADay() {
        let config = HabitTargetConfig(
            target: .quota(count: 3, period: .week), perDay: HabitDayAmount(target: .quota(count: 2, period: .week))
        )
        XCTAssertEqual(HabitTargetValidator.validate(config), .invalidTarget)
    }

    private func streak(_ config: HabitTargetConfig?, done: [Int], amount: Double? = nil) -> Int {
        var habit = HabitLoggingFixture.habit(createdAt: today)
        habit.targetConfig = config
        let occurrences = done.map { daysAgo in
            HabitLoggingFixture.occurrence(
                of: habit, on: calendar.date(byAdding: .day, value: -daysAgo, to: today)!, .completed, amount: amount
            )
        }
        return HabitRunBuilder.run(for: habit, occurrences: occurrences, referenceDate: today, calendar: calendar).current
    }
}
