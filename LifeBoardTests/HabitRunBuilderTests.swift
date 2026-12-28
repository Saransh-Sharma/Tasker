import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// The shared streak rule, fed from stored check-ins.
final class HabitRunBuilderTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        calendar.firstWeekday = 2
        return calendar
    }()
    /// Sunday 9 August 2026, the last day of a Monday-first week.
    private var today: Date { calendar.date(from: DateComponents(year: 2026, month: 8, day: 9, hour: 12))! }

    func testStreakCountsTheWholeHistoryNotTheLastMonth() {
        let habit = habit()
        let run = HabitRunBuilder.run(
            for: habit, occurrences: (0..<120).map { occurrence(habit, daysAgo: $0, .completed) },
            referenceDate: today, calendar: calendar
        )
        XCTAssertEqual(run.current, 120)
        XCTAssertEqual(run.best, 120)
    }

    func testPlannedDaysOffDoNotSpendACoverDay() {
        let habit = habit()
        let trip = (2...6).map { day(daysAgo: $0) }
        let run = HabitRunBuilder.run(
            for: habit,
            occurrences: (0..<20).map { occurrence(habit, daysAgo: $0, (2...6).contains($0) ? .missed : .completed) },
            policy: HabitResiliencePolicy(habitID: habit.id, offDays: Set(trip)),
            referenceDate: today, calendar: calendar
        )
        XCTAssertEqual(run.current, 15)
        XCTAssertEqual(run.coversLeft, HabitRun.maximumCover)
    }

    func testTodayStillOpenNeverBreaksTheRun() {
        let habit = habit()
        let run = HabitRunBuilder.run(
            for: habit,
            occurrences: [occurrence(habit, daysAgo: 1, .completed), occurrence(habit, daysAgo: 0, .pending)],
            referenceDate: today, calendar: calendar
        )
        XCTAssertEqual(run.current, 1)
        XCTAssertEqual(run.coversLeft, HabitRun.maximumCover)
    }

    func testReachingTheSmallVersionKeepsTheDay() {
        let habit = habit(target: .quantitative(value: 30, unit: "min"), minimum: .quantitative(value: 5, unit: "min"))
        let run = HabitRunBuilder.run(
            for: habit,
            occurrences: [
                occurrence(habit, daysAgo: 2, .completed, amount: 30),
                occurrence(habit, daysAgo: 1, .pending, amount: 5),
                occurrence(habit, daysAgo: 0, .pending, amount: 6),
            ],
            referenceDate: today, calendar: calendar
        )
        XCTAssertEqual(run.current, 3)
        XCTAssertEqual(run.coversLeft, HabitRun.maximumCover)
    }

    func testWeeklyGoalIgnoresQuietDays() {
        let habit = habit(target: .quota(count: 3, period: .week))
        // Mon, Wed and Fri for three weeks; every other day left alone.
        let done: Set<Int> = [2, 4, 6, 9, 11, 13, 16, 18, 20]
        let run = HabitRunBuilder.run(
            for: habit,
            occurrences: (0...20).map { occurrence(habit, daysAgo: $0, done.contains($0) ? .completed : .pending) },
            referenceDate: today, calendar: calendar
        )
        XCTAssertEqual(run.current, 9)
    }

    func testWeekOffDoesNotEndAWeeklyGoal() {
        let habit = habit(target: .quota(count: 3, period: .week))
        let run = HabitRunBuilder.run(
            for: habit,
            occurrences: [2, 4, 6, 16, 18, 20].map { occurrence(habit, daysAgo: $0, .completed) },
            policy: HabitResiliencePolicy(habitID: habit.id, offDays: Set((7...13).map { day(daysAgo: $0) })),
            referenceDate: today, calendar: calendar
        )
        XCTAssertEqual(run.current, 6)
    }

    func testQuitHabitEndsAtALapse() {
        let habit = habit(kind: .negative)
        let run = HabitRunBuilder.run(
            for: habit,
            occurrences: (0..<10).map { occurrence(habit, daysAgo: $0, $0 == 3 ? .failed : .completed) },
            referenceDate: today, calendar: calendar
        )
        XCTAssertEqual(run.current, 3)
        XCTAssertEqual(run.best, 6)
    }

    private func habit(kind: HabitKind = .positive, target: HabitTarget? = nil, minimum: HabitTarget? = nil) -> HabitDefinitionRecord {
        var habit = HabitDefinitionRecord(
            id: UUID(), lifeAreaID: UUID(), title: "Read", habitType: "check_in", kindRaw: kind.rawValue,
            trackingModeRaw: HabitTrackingMode.dailyCheckIn.rawValue, createdAt: today, updatedAt: today
        )
        habit.targetConfig = target.map { HabitTargetConfig(target: $0, minimumTarget: minimum) }
        return habit
    }

    private func date(daysAgo: Int) -> Date { calendar.date(byAdding: .day, value: -daysAgo, to: today)! }

    private func day(daysAgo: Int) -> PlanningDay {
        PlanningDay(date: date(daysAgo: daysAgo), timeZone: calendar.timeZone, calendar: calendar)
    }

    private func occurrence(_ habit: HabitDefinitionRecord, daysAgo: Int, _ state: OccurrenceState, amount: Double? = nil) -> OccurrenceDefinition {
        let date = date(daysAgo: daysAgo)
        return OccurrenceDefinition(
            id: UUID(), occurrenceKey: "k\(daysAgo)", scheduleTemplateID: UUID(), sourceType: .habit, sourceID: habit.id,
            scheduledAt: date, state: state, isGenerated: true, createdAt: date, updatedAt: date, recordedValue: amount
        )
    }

    /// Resuming a paused habit fills in the last two weeks. Nobody was asked on
    /// those days, so they cannot end a streak.
    func testDaysRecordedAfterTheyWereOverAreIgnored() {
        let habit = habit()
        let paused = (1...5).map { daysAgo -> OccurrenceDefinition in
            var late = occurrence(habit, daysAgo: daysAgo, .pending)
            late.createdAt = date(daysAgo: 0)
            return late
        }
        let run = HabitRunBuilder.run(
            for: habit, occurrences: (6..<16).map { occurrence(habit, daysAgo: $0, .completed) } + paused,
            referenceDate: today, calendar: calendar
        )
        XCTAssertEqual(run.current, 10)
        XCTAssertEqual(run.coversLeft, HabitRun.maximumCover)
    }
}
