import XCTest
@testable import LifeBoard

final class InsightsWindowTests: XCTestCase {
    private typealias Support = InsightsTestSupport

    private func window(_ events: [NormalizedLifeEvent], now: Date = Support.now) throws -> InsightWindow {
        try XCTUnwrap(InsightWindow.make(events: events, now: now, calendar: Support.calendar))
    }

    func testClaimDetailsAndHideShareOneWindow() throws {
        let events = Support.twoWeeks()
        let snapshot = InsightsRenderSnapshot.build(
            authorizedEvents: events, lens: .overview, now: Support.now, calendar: Support.calendar
        )
        let window = try XCTUnwrap(snapshot.window)
        let habits = events.filter { $0.domain == "habit" }

        XCTAssertEqual(window.claim, "Habits on 6 of 7 days, up from 3")
        XCTAssertEqual(window.days, (0...6).reversed().map(Support.day))
        XCTAssertEqual(window.comparisonDays, (7...13).reversed().map(Support.day))

        XCTAssertEqual(snapshot.coverage.map(\.count), [6, 3])
        XCTAssertEqual(snapshot.coverage.map { $0.missing.count }, [1, 4])
        XCTAssertEqual(snapshot.coverage.map(\.days), [window.days, window.comparisonDays])

        // Details lists the records the claim counted, and no others.
        XCTAssertEqual(snapshot.events, window.records)
        XCTAssertEqual(Set(snapshot.events.map(\.id)), Set(habits.map(\.id)))

        // Eva gets the same claim, days and record ids.
        let request = window.evaRequest(now: Support.now, calendar: Support.calendar, locale: Support.locale)
        XCTAssertEqual(request.context.kind, .insight)
        XCTAssertEqual(request.context.summary, window.claim)
        XCTAssertEqual(Set(request.context.recordIDs), Set(habits.map(\.sourceID)))
        XCTAssertTrue(request.prompt.contains("Dec 23 – 29, compared with Dec 16 – 22"), request.prompt)

        // Hide is keyed by the claim and its days.
        let suite = "InsightsWindowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        EvaInsightStateStore.dismiss(insightID: window.id, kind: "insights_overview", now: Support.now, defaults: defaults)

        let anotherLog = try self.window(events + [Support.event("habit", daysAgo: 0, hour: 11)])
        XCTAssertTrue(EvaInsightStateStore.isDismissed(anotherLog.id, defaults: defaults), "One more log keeps it hidden")

        let tomorrow = try XCTUnwrap(Support.calendar.date(byAdding: .day, value: 1, to: Support.now))
        let nextWindow = try self.window(events, now: tomorrow)
        XCTAssertFalse(EvaInsightStateStore.isDismissed(nextWindow.id, defaults: defaults), "New days are a new insight")
    }

    func testAClaimIsACountBesideTheWeekBefore() throws {
        let fewer = [0, 1, 7, 8, 9, 10, 13].map { Support.event("focus", daysAgo: $0) }
        XCTAssertEqual(try window(fewer).claim, "Focus on 2 of 7 days, down from 5")

        let level = [0, 1, 7, 13].map { Support.event("focus", daysAgo: $0) }
        XCTAssertEqual(try window(level).claim, "Focus on 2 of 7 days, same as the week before")
    }

    func testNothingInTwoWeeksMakesNoClaim() {
        let old = [Support.event("habit", daysAgo: 40)]
        XCTAssertNil(InsightWindow.make(events: old, now: Support.now, calendar: Support.calendar))
        XCTAssertNil(InsightWindow.make(events: [], now: Support.now, calendar: Support.calendar))
    }

    /// The snapshot stamps habits with the time of the read, so a habit kept
    /// all week used to count as one day.
    func testHabitLogsKeepTheirOwnDays() throws {
        let habitID = UUID()
        let occurrences = [1, 2, 3].map { daysAgo in
            HabitOccurrenceEvidence(
                habitID: habitID,
                day: PlanningDay(
                    date: Support.day(daysAgo), timeZone: Support.calendar.timeZone, calendar: Support.calendar
                ),
                resolution: daysAgo == 2 ? .missing : .completed
            )
        }
        let events = InsightsRecordHistory.events(
            snapshot: [Support.event("habit", daysAgo: 0, display: "Habit history")],
            water: [],
            habits: [habitID: occurrences],
            habitTitles: [habitID: "Read"],
            trackers: [],
            trackerEntries: [],
            now: Support.now,
            calendar: Support.calendar
        )
        XCTAssertEqual(Set(events.map(\.occurredAt)), [Support.day(1), Support.day(3)])
        XCTAssertEqual(Set(events.compactMap { $0.evidence.first?.display }), ["Read"])
    }

    func testAHabitComparisonNeedsFiveDaysEachSideAndFourteenInAll() throws {
        let habitID = UUID()
        func comparison(habitDays: [Int], focusDays: [Int]) -> InsightHabitComparison? {
            InsightHabitComparison.best(
                events: habitDays.map { Support.event("habit", daysAgo: $0, sourceID: habitID, display: "Read") }
                    + focusDays.map { Support.event("focus", daysAgo: $0) },
                now: Support.now,
                calendar: Support.calendar
            )
        }
        // Fourteen days: six with the habit, eight without.
        let result = try XCTUnwrap(comparison(habitDays: [1, 3, 5, 7, 9, 14], focusDays: [1, 3, 5, 7, 2]))
        XCTAssertEqual(result.title, "On days with Read")
        XCTAssertEqual(result.detail, "Focus on 4 of 6 days · other days 1 of 8")

        XCTAssertNil(comparison(habitDays: [1, 3, 5, 7, 9, 13], focusDays: [1, 3, 5, 7]), "Thirteen days in all")
        XCTAssertNil(comparison(habitDays: [1, 3, 5, 14], focusDays: [1, 3, 5]), "Four days with the habit")
        XCTAssertNil(comparison(habitDays: Array(1...10) + [14], focusDays: [1, 3, 5]), "Three days without it")
    }
}
