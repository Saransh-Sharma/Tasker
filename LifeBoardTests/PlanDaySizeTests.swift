import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// One figure for a day, on Home, in Plan's header, in Plan's week and in Make it fit.
final class PlanDaySizeTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    /// December 2026; the 29th is a Tuesday.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 29) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func planningDay(_ day: Int) -> PlanningDay {
        PlanningDay(date: at(0, day: day), timeZone: calendar.timeZone, calendar: calendar)
    }

    private func snapshot(_ tasks: [PlanningTaskSummary], day: Int = 29, now: Date, hours: Bool = true) -> PlanDaySnapshot {
        let interval = WorkingHoursInterval(startMinute: 8 * 60, endMinute: 18 * 60)
        return PlanDayProjectionInputs(
            tasks: tasks,
            allBlocks: [],
            workingProfile: WorkingHoursProfile(
                name: "Test", intervalsByWeekday: hours ? Dictionary(uniqueKeysWithValues: (1...7).map { ($0, [interval]) }) : [:],
                bufferDuration: 30 * 60
            ),
            calendarContext: .init(authorization: .notDetermined),
            calendarState: .notRequested,
            calendar: calendar,
            now: now
        ).snapshot(for: planningDay(day))
    }

    /// Four hours planned for the day and eight more only due on it.
    private var tasks: [PlanningTaskSummary] {
        [
            RitualTaskFixture.task("Planned", planned: planningDay(29), minutes: 240),
            RitualTaskFixture.task("Due", due: at(17), minutes: 480)
        ]
    }

    func testEveryScreenSaysTheSame() throws {
        for now in [at(0, 7), at(16)] {
            let snapshot = snapshot(tasks, now: now)
            let week = SlippingDay.budget(for: snapshot, openTasks: tasks, now: now, calendar: calendar)
            let open = HomeDayFacts.openTasks(in: tasks, plan: snapshot, now: now, calendar: calendar)
            let facts = HomeDayFacts.make(openTasks: open, plan: snapshot, now: now, calendar: calendar)
            let header = try XCTUnwrap(SlippingDay.overrun(in: facts, now: now, calendar: calendar))
            let fit = FitDraft(day: FitDay(
                now: now, tasks: open, blocks: snapshot.blocks, fixed: snapshot.commitments,
                workingHours: snapshot.workingIntervals
            ), calendar: calendar).fit

            XCTAssertEqual(header, now == at(16) ? 10 * 3_600 : 2 * 3_600)
            XCTAssertEqual(week.overloadDuration, header)
            XCTAssertEqual(fit.over, header)
            XCTAssertEqual(HomeHeaderLine(date: "", facts: facts, now: now, calendar: calendar).over, header)
        }
    }

    func testAnotherDayCountsWhole() {
        let now = at(16, day: 28)
        let budget = SlippingDay.budget(for: snapshot(tasks, now: now), openTasks: tasks, now: now, calendar: calendar)
        XCTAssertEqual(budget.overloadDuration, 2 * 3_600)

        let empty = SlippingDay.budget(for: snapshot([], day: 30, now: now), openTasks: tasks, now: now, calendar: calendar)
        XCTAssertEqual(empty.remainingKnownCapacity, 10 * 3_600)
    }

    func testNoWorkingHoursStillSaysSoUntilTodayIsOver() {
        let morning = at(8), late = at(20)
        let quiet = SlippingDay.budget(
            for: snapshot(tasks, now: morning, hours: false), openTasks: tasks, now: morning, calendar: calendar
        )
        XCTAssertEqual(PlanCapacityCopy.openLabel(quiet), "No working hours set")
        let over = SlippingDay.budget(
            for: snapshot(tasks, now: late, hours: false), openTasks: tasks, now: late, calendar: calendar
        )
        XCTAssertEqual(over.overloadDuration, 8 * 3_600)
        XCTAssertEqual(PlanCapacityCopy.openLabel(over), PlanCapacityCopy.overLabel(8 * 3_600))
    }

    /// The setting decides where Plan's week starts, not the phone's region.
    @MainActor
    func testTheWeekFollowsTheSetting() async throws {
        let storage = try MoveTestStore()
        var region = calendar
        region.firstWeekday = Weekday.sunday.number
        let store = PlanStore(
            planningRepository: storage.planning,
            blockRepository: storage.planning,
            calendarRepository: StubDayCalendarRepository(access: .notDetermined),
            now: at(12, day: 30),
            calendar: region
        )
        await store.load()
        XCTAssertEqual(store.weekSnapshot?.days.first?.day, planningDay(27))

        await store.followWeekStart(.monday)
        let days = try XCTUnwrap(store.weekSnapshot?.days.map(\.day))
        XCTAssertEqual(days.first, planningDay(28))
        let title = try XCTUnwrap(PlanWeekLayout.rangeTitle(days, calendar: region))
        XCTAssertTrue(title.contains("Dec 28") && title.contains("Jan 3"), title)
    }
}
