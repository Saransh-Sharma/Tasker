import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class WelcomeBackPolicyTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 9))! }

    func testAWeekAwayIsWelcomedOnceThatDay() throws {
        let suite = "WelcomeBackPolicyTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func visit(_ days: Int) -> Bool {
            WelcomeBackPolicy.recordVisit(now: day(days), defaults: defaults, calendar: calendar)
        }

        XCTAssertFalse(visit(0), "A first visit is not a return")
        XCTAssertFalse(visit(6))
        XCTAssertTrue(visit(13))
        XCTAssertTrue(visit(13), "Still there if the app is reopened that day")
        WelcomeBackPolicy.dismiss(defaults: defaults)
        XCTAssertFalse(visit(13))
        XCTAssertFalse(visit(14))
    }

    func testOnlyTasksWhoseDayIsGoneAreSetAside() {
        let tasks = [
            task("Old deadline", due: -10),
            task("Old plan", planned: -5),
            task("Just past", due: -1),
            task("Due soon, planned long ago", due: 2, planned: -9),
            task("Old deadline, planned today", due: -10, planned: 0),
            task("Must do", due: -10, level: .mustDo),
            task("No day"),
            task("Already set aside", due: -10, disposition: .someday),
        ]
        XCTAssertEqual(
            WelcomeBackPolicy.olderTasks(in: tasks, now: now, calendar: calendar).map(\.title),
            ["Old deadline", "Old plan"]
        )
    }

    // The card no longer offers a task of its own (plan C17); Now does.

    // MARK: The card

    /// The card was drawn before the tasks were read, or after a read that
    /// failed: a title and a close button, with no count and nothing to press.
    func testTheCardWaitsForTheTasks() {
        let tasks = [task("Old plan", planned: -9), task("Old deadline", due: -5)]
        func content(loaded: Bool, returnDay: Bool = true, tasks: [PlanningTaskSummary]) -> WelcomeBackContent? {
            .make(hasLoadedTasks: loaded, isReturnDay: returnDay, tasks: tasks, easing: nil, now: now, calendar: calendar)
        }
        XCTAssertNil(content(loaded: false, tasks: []))
        XCTAssertNil(content(loaded: false, tasks: tasks))
        XCTAssertNil(content(loaded: true, tasks: []), "Nothing to say, no card")
        XCTAssertNil(content(loaded: true, returnDay: false, tasks: tasks), "Asked once, on the day of the return")

        let shown = content(loaded: true, tasks: tasks)
        XCTAssertEqual(shown?.title, "2 tasks from earlier")
        XCTAssertEqual(shown?.fact, "Oldest is 9 days old")
        let one = content(loaded: true, tasks: [tasks[1]])
        XCTAssertEqual(one?.title, "1 task from earlier")
        XCTAssertEqual(one?.fact, "5 days old")
        XCTAssertEqual(WelcomeBackContent.receipt(count: 4), "Moved 4 to Someday")
    }

    // MARK: Easing back

    func testEasingLastsAsLongAsTheAbsenceUpToSeven() throws {
        func lastDay(away: Int) -> Date? {
            EasingBack(daysAway: away, returning: now, calendar: calendar)?.lastDay
        }
        XCTAssertNil(lastDay(away: 2), "A weekend is not an absence")
        XCTAssertEqual(lastDay(away: 3), calendar.startOfDay(for: day(2)), "The return is the first of three")
        XCTAssertEqual(lastDay(away: 7), calendar.startOfDay(for: day(6)))
        XCTAssertEqual(lastDay(away: 90), calendar.startOfDay(for: day(6)))

        let defaults = try makeDefaults()
        _ = WelcomeBackPolicy.recordVisit(now: day(-12), defaults: defaults, calendar: calendar)
        XCTAssertEqual(EasingBack.startDayPicks(now: day(-12), defaults: defaults, calendar: calendar), 3)
        XCTAssertTrue(WelcomeBackPolicy.recordVisit(now: now, defaults: defaults, calendar: calendar))
        WelcomeBackPolicy.dismiss(defaults: defaults)
        let easing = EasingBack.current(now: now, defaults: defaults, calendar: calendar)
        XCTAssertEqual(easing?.title(calendar: calendar), "Easing back until Jan 4")
        XCTAssertEqual(EasingBack.startDayPicks(now: now, defaults: defaults, calendar: calendar), 2)

        // Opening every day in between does not make it longer.
        for offset in 1...6 {
            XCTAssertFalse(WelcomeBackPolicy.recordVisit(now: day(offset), defaults: defaults, calendar: calendar))
            XCTAssertEqual(EasingBack.startDayPicks(now: day(offset), defaults: defaults, calendar: calendar), 2)
        }
        XCTAssertEqual(EasingBack.startDayPicks(now: day(7), defaults: defaults, calendar: calendar), 3)
    }

    func testFullDayEndsIt() throws {
        let defaults = try makeDefaults()
        EasingBack(daysAway: 7, returning: now, calendar: calendar)?.begin(defaults: defaults)
        XCTAssertNotNil(EasingBack.current(now: now, defaults: defaults, calendar: calendar))

        EasingBack.end(defaults: defaults)

        XCTAssertNil(EasingBack.current(now: now, defaults: defaults, calendar: calendar))
        XCTAssertEqual(EasingBack.startDayPicks(now: now, defaults: defaults, calendar: calendar), 3)
    }

    // MARK: The habit line

    func testOnlyAStreakThatCanReconnectIsNamed() {
        let short = reading("Walk", days: 5, missed: 4), long = reading("Read", days: 14, missed: 4)
        XCTAssertEqual(WelcomeBackHabitLine.text(in: [short, long]), "Read · 2 days in a row reconnects 14")
        XCTAssertNil(WelcomeBackHabitLine.text(in: [reading("Plan", days: 5, missed: 0)]))
        XCTAssertNil(WelcomeBackHabitLine.text(in: []))
    }

    /// `days` shown up, then `missed` days, ending yesterday.
    private func reading(_ title: String, days: Int, missed: Int) -> HabitStreakReading {
        let today = HabitRun.dayNumber(for: calendar.startOfDay(for: now), calendar: calendar)
        let entries = (1...(days + missed)).map { index in
            HabitRun.Entry(number: today - days - missed + index - 1, day: index <= days ? .done : .notDone)
        }
        return HabitStreakReading(habitID: UUID(), title: title, run: .daily(entries), now: now, calendar: calendar)
    }

    func testLighterDaysFollowLocalDatesAndIgnoreRepeatedSuggestions() throws {
        let defaults = try makeDefaults()
        let suggestion = try XCTUnwrap(EasingBack(daysAway: 7, returning: now, calendar: calendar))
        EasingBack.choose(days: 3, now: now, defaults: defaults, calendar: calendar)
        WelcomeBackPolicy.dismiss(defaults: defaults)
        suggestion.begin(defaults: defaults, now: now, calendar: calendar)
        let period = EasingBack.current(now: now, defaults: defaults, calendar: calendar)
        XCTAssertEqual(period?.lastDay, calendar.startOfDay(for: day(2)))
        var local = calendar
        local.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let last = try XCTUnwrap(local.date(from: DateComponents(year: 2026, month: 12, day: 31)))
        XCTAssertEqual(EasingBack.current(now: last, defaults: defaults, calendar: local)?.lastDay, last)
        XCTAssertNil(EasingBack.current(now: day(3), defaults: defaults, calendar: calendar))
        EasingBack.end(defaults: defaults, calendar: calendar)
        suggestion.begin(defaults: defaults, now: now, calendar: calendar)
        XCTAssertNil(EasingBack.current(now: now, defaults: defaults, calendar: calendar))
    }

    private func makeDefaults() throws -> UserDefaults {
        let suite = "WelcomeBackPolicyTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: now)! }

    private func task(
        _ title: String, due: Int? = nil, planned: Int? = nil, minutes: Double? = nil,
        level: TaskCommitmentLevel = .standard, disposition: UnscheduledDisposition = .inbox
    ) -> PlanningTaskSummary {
        let id = UUID()
        return PlanningTaskSummary(
            id: id, title: title, dueDate: due.map(day), estimatedDuration: minutes.map { $0 * 60 },
            metadata: PlanningTaskMetadata(
                taskID: id,
                planningDay: planned.map { PlanningDay(date: day($0), timeZone: calendar.timeZone, calendar: calendar) },
                commitmentLevel: level, unscheduledDisposition: disposition
            )
        )
    }

    func testTasksSetAsideAreNotLateOnWidgets() {
        let late = TaskDefinition(title: "Late", dueDate: day(-9)), aside = TaskDefinition(title: "Aside", dueDate: day(-9))
        let ahead = TaskDefinition(title: "Aside, due later", dueDate: day(4))
        let left = SetAsideTasks.removing(from: [late, aside, ahead], setAside: [aside.id, ahead.id], now: now, calendar: calendar)
        XCTAssertEqual(left.map(\.title), ["Late", "Aside, due later"])
    }
}
