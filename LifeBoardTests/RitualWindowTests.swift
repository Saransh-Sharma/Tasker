import XCTest
@testable import LifeBoard

@MainActor
final class RitualWindowTests: XCTestCase {
    private let calendar = DayCloseTestSupport.calendar
    private var midnight: Date { DayCloseTestSupport.time(hour: 0) }
    private var dayBefore: Date { midnight.addingTimeInterval(-24 * 3_600) }

    func testOneAMClosesYesterday() async throws {
        let oneAM = DayCloseTestSupport.time(hour: 1)
        let closing = RitualWindow.day(for: oneAM, calendar: calendar)
        XCTAssertEqual(closing, dayBefore)
        XCTAssertEqual(RitualWindow.day(for: closing, calendar: calendar), closing, "Asking twice moves nothing")

        let coordinator = KeepingScenarioCoordinator()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "RitualWindowTests.\(UUID().uuidString)"))
        let left = RitualTaskFixture.task("Left", planned: DayCloseTestSupport.yesterday)
        let store = DayCloseStore(
            reader: RecordedDayCloseReader(tasks: [left, RitualTaskFixture.task("New day", planned: DayCloseTestSupport.day)]),
            scenarios: coordinator,
            day: PlanningDay(date: closing, timeZone: calendar.timeZone, calendar: calendar),
            calendar: calendar,
            closureLog: DayLoopClosureLog(defaults: defaults)
        )
        await store.load()
        XCTAssertEqual(store.unfinished.map(\.title), ["Left"])
        await store.close(now: oneAM)

        let applied = await coordinator.scenarios
        XCTAssertEqual(applied.first?.receiptSource, "planning.scenario.dayClose.2026-07-30")
        XCTAssertEqual(store.noteDate(now: oneAM), midnight.addingTimeInterval(-60))
    }

    func testTheDayTurnsAtThree() {
        let three = DayCloseTestSupport.time(hour: 3)
        XCTAssertEqual(RitualWindow.day(for: three, calendar: calendar), three)
        XCTAssertEqual(RitualWindow.day(for: DayCloseTestSupport.time(hour: 2, minute: 59), calendar: calendar), dayBefore)
        // A notification sends the day alone, as its midnight.
        XCTAssertEqual(RitualWindow.day(for: midnight, calendar: calendar), midnight)
    }

    func testNotTonightLastsUntilTheRitualDayEnds() throws {
        let suite = "RitualWindowTests.snooze.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let snoozes = DayCompassSnoozeStore(userDefaults: defaults)
        func isSnoozed(_ date: Date) -> Bool {
            snoozes.load(now: date, calendar: calendar).isSnoozed(.eveningReview, at: date)
        }

        // Said the evening before, and said after midnight: both end at 3 AM.
        for said in [midnight.addingTimeInterval(-3 * 3_600), DayCloseTestSupport.time(hour: 1)] {
            snoozes.snoozeUntilEndOfDay(flow: .eveningReview, now: said, calendar: calendar)
            XCTAssertTrue(isSnoozed(DayCloseTestSupport.time(hour: 2, minute: 59)))
            XCTAssertFalse(isSnoozed(DayCloseTestSupport.time(hour: 3)))
        }
    }

    func testTheClosingTimeDefaultsToSix() {
        XCTAssertEqual(RitualWindow(preferences: NotificationPreferences()), RitualWindow(closeHour: 18))
    }

    func testTheEveningStartsAtThePersonsOwnTime() {
        func isEvening(_ window: RitualWindow, _ hour: Int, _ minute: Int = 0) -> Bool {
            window.isEvening(DayCloseTestSupport.time(hour: hour, minute: minute), calendar: calendar)
        }
        let late = RitualWindow(closeHour: 21, closeMinute: 30)
        XCTAssertFalse(isEvening(late, 18))
        XCTAssertFalse(isEvening(late, 21, 29))
        XCTAssertTrue(isEvening(late, 21, 30))
        XCTAssertTrue(isEvening(late, 1))
        XCTAssertFalse(isEvening(late, 3))

        let pastMidnight = RitualWindow(closeHour: 0, closeMinute: 30)
        XCTAssertTrue(isEvening(pastMidnight, 1))
        XCTAssertFalse(isEvening(pastMidnight, 20))
    }
}
