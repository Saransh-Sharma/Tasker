import XCTest
@testable import LifeBoard

/// T34: focus on the days a habit was done, beside the other days.
final class HabitDayComparisonTests: XCTestCase {
    private typealias Support = InsightsTestSupport
    private let habitID = UUID()

    /// `created` and the day lists are days before today.
    private func comparison(
        done: [Int],
        focus: [Int],
        created: Int? = 14,
        policy: HabitResiliencePolicy? = nil
    ) -> InsightHabitComparison? {
        ranked(done: done, focus: focus, created: created, policy: policy).first
    }

    private func ranked(
        done: [Int], focus: [Int], created: Int?, policy: HabitResiliencePolicy? = nil
    ) -> [InsightHabitComparison] {
        InsightHabitComparison.ranked(
            events: done.map { Support.event("habit", daysAgo: $0, sourceID: habitID, display: "Read") }
                + focus.map { Support.event("focus", daysAgo: $0) },
            spans: [habitID: InsightHabitSpan(createdAt: created.map { Support.day($0).addingTimeInterval(50_000) }, policy: policy)],
            now: Support.now,
            calendar: Support.calendar
        )
    }

    private func planningDay(_ daysAgo: Int) -> PlanningDay {
        PlanningDay(date: Support.day(daysAgo), timeZone: Support.calendar.timeZone, calendar: Support.calendar)
    }

    func testNeedsFiveDaysEachSideAndFourteenTotal() throws {
        XCTAssertNotNil(comparison(done: [1, 2, 3, 4, 5], focus: [1, 2, 3, 4]), "5 and 9")
        XCTAssertNotNil(comparison(done: Array(1...9), focus: [1, 2, 3, 4, 5]), "9 and 5")

        XCTAssertNil(comparison(done: [1, 2, 3, 4], focus: [1, 2, 3, 4]), "4 and 10")
        XCTAssertNil(comparison(done: Array(1...10), focus: [1, 2, 3, 4, 5]), "10 and 4")
        XCTAssertNil(comparison(done: [1, 2, 3, 4, 5, 6], focus: [1, 2, 3, 4], created: 13), "13 in all")
    }

    func testBothCountsAreAlwaysShownAndNoCauseIsNamed() throws {
        // 23 days: read on 11, not on 12.
        let result = try XCTUnwrap(comparison(
            done: Array(1...11), focus: Array(1...8) + [12, 13, 14, 15], created: 23
        ))
        XCTAssertEqual(result.detail, "Focus on 8 of 11 days · other days 4 of 12")
        let words = "\(result.title) \(result.detail)".lowercased()
        for banned in DailyCorrelationEngine.forbiddenWords + ["improves", "%"] {
            XCTAssertFalse(words.contains(banned), banned)
        }
    }

    /// Nothing was logged between the day the habit was made and its first
    /// log. Those are other days, not absent ones.
    func testDaysWithNoLogsAreOtherDays() throws {
        let result = try XCTUnwrap(comparison(done: [1, 2, 3, 4, 5], focus: [1, 2, 3, 4, 14], created: 14))
        XCTAssertEqual(result.detail, "Focus on 4 of 5 days · other days 1 of 9")
    }

    func testDaysOffAndPausedDaysAreOnNeitherSide() throws {
        // Day 1 was done, day 7 was not; both were days off. Days 8 to 10 were paused.
        let policy = HabitResiliencePolicy(
            habitID: habitID,
            offDays: [planningDay(1), planningDay(7)],
            vacationRanges: [HabitVacationRange(startDay: planningDay(10), endDay: planningDay(8))]
        )
        let result = try XCTUnwrap(comparison(
            done: [1, 2, 3, 4, 5, 6], focus: [1, 2, 3, 4, 5, 6, 7, 8, 9], created: 20, policy: policy
        ))
        XCTAssertEqual(result.detail, "Focus on 5 of 5 days · other days 0 of 10")
        let shown = Set(result.whyRows.flatMap(\.marks).map(\.day))
        XCTAssertTrue(shown.isDisjoint(with: [1, 7, 8, 9, 10].map(Support.day)))

        // The same days off leave a 14-day habit short of the floor.
        XCTAssertNil(comparison(done: [1, 2, 3, 4, 5, 6], focus: [2, 3, 4, 5], created: 14, policy: policy))
    }

    func testDaysBeforeTheHabitExistedAreOnNeitherSide() throws {
        let focus = [1, 2, 3, 4, 5] + Array(16...25)
        let result = try XCTUnwrap(comparison(done: [1, 2, 3, 4, 5, 20], focus: focus, created: 15))
        XCTAssertEqual(result.detail, "Focus on 5 of 5 days · other days 0 of 10")
    }

    /// Habit logs are read for 30 days with today, so an older day is unknown.
    func testOnlyDaysWithLoadedLogsAreCompared() throws {
        let result = try XCTUnwrap(comparison(done: [1, 2, 3, 4, 5], focus: [1, 2, 3, 4], created: 200))
        XCTAssertEqual(result.habitDays + result.otherDays, InsightsRecordHistory.daysRead - 1)
    }

    func testWhyListsTheDaysOnEachSide() throws {
        let result = try XCTUnwrap(comparison(done: [1, 3, 5, 7, 9], focus: [1, 3, 5, 2]))
        XCTAssertEqual(result.whyRows.map(\.title), ["With Read", "Other days"])
        XCTAssertEqual(result.whyRows[0].marks.map(\.day), [9, 7, 5, 3, 1].map(Support.day))
        XCTAssertEqual(result.whyRows[0].marks.filter(\.isCounted).map(\.day), [5, 3, 1].map(Support.day))
        XCTAssertEqual(result.whyRows[1].marks.map(\.day), [14, 13, 12, 11, 10, 8, 6, 4, 2].map(Support.day))
        XCTAssertEqual(result.whyRows[1].marks.filter(\.isCounted).map(\.day), [Support.day(2)])
    }

    func testHideIsStoredAndOutlastsNewDays() throws {
        let suite = "HabitDayComparisonTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = ranked(done: [1, 2, 3, 4, 5], focus: [1, 2, 3, 4], created: 14)
        let hidden = try XCTUnwrap(first.first)
        EvaInsightStateStore.dismiss(
            insightID: hidden.id, kind: InsightHabitComparison.hiddenKind, now: Support.now, defaults: defaults
        )

        // A relaunch reads the same defaults; the days have moved on.
        let relaunched = try XCTUnwrap(UserDefaults(suiteName: suite))
        let stored = EvaInsightStateStore.load(defaults: relaunched).dismissedInsightIDs
        let later = ranked(done: [1, 2, 3, 4, 5, 6], focus: [1, 2, 3, 4], created: 15)
        XCTAssertFalse(later.isEmpty)
        XCTAssertNil(InsightHabitComparison.firstShown(of: later, hidden: stored))

        EvaInsightStateStore.restore(insightID: hidden.id, defaults: defaults)
        let restored = EvaInsightStateStore.load(defaults: defaults).dismissedInsightIDs
        XCTAssertEqual(InsightHabitComparison.firstShown(of: later, hidden: restored)?.id, hidden.id)
    }

    /// Under two weeks the early card counts the days instead.
    func testTheEarlyCardStandsInUnderFourteenDays() throws {
        let events = (0...8).map { Support.event("habit", daysAgo: $0, sourceID: habitID, display: "Read") }
        let snapshot = InsightsRenderSnapshot.build(
            authorizedEvents: events, lens: .overview, now: Support.now, calendar: Support.calendar
        )
        XCTAssertTrue(snapshot.habitComparisons.isEmpty)
        XCTAssertEqual(snapshot.window?.claim, "Day 9 of 14 · Habits on 9 of 9 days")
    }
}
