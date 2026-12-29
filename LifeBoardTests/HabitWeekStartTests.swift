import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Weekly goals follow "Week starts on", whatever the device says.
final class HabitWeekStartTests: XCTestCase {
    private let goal = HabitPeriodGoal(HabitTargetConfig(target: .quota(count: 3, period: .week)))!

    /// Monday 3, Wednesday 5 and Sunday 9 August 2026.
    private var marks: [HabitDayMark] {
        (3...9).map { HabitDayMark(date: day($0), state: [3, 5, 9].contains($0) ? .success : .none) }
    }

    func testSundayCountsInTheChosenWeek() {
        // A device set the other way must not change either answer.
        for deviceFirstWeekday in [1, 2] {
            var device = base
            device.firstWeekday = deviceFirstWeekday
            let mondayFirst = Calendar.habitWeek(weekStartsOn: .monday, using: device)
            let sundayFirst = Calendar.habitWeek(weekStartsOn: .sunday, using: device)

            XCTAssertEqual(goal.daysDone(in: marks, on: day(9), calendar: mondayFirst), 3)
            XCTAssertEqual(goal.daysDone(in: marks, on: day(9), calendar: sundayFirst), 1)

            XCTAssertTrue(goal.shortfallDays(in: marks, now: day(10), calendar: mondayFirst).isEmpty)
            XCTAssertEqual(goal.shortfallDays(in: marks, now: day(10), calendar: sundayFirst), [day(8)])
        }
    }

    @MainActor
    func testChangingWeekStartRecomputes() async throws {
        let suiteName = "HabitWeekStartTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = WorkspacePreferencesStore(defaults: defaults)
        store.save(WorkspacePreferences(weekStartsOn: .monday))
        let spy = HabitStreakRecountSpy()
        let recounter = HabitWeekStartRecounter(store: store)
        await recounter.install(recompute: spy)
        let settings = SettingsViewModel(
            notificationPreferencesStore: NotificationPreferencesStore(defaults: defaults),
            workspacePreferencesStore: store,
            calendarIntegrationService: CalendarIntegrationService(provider: nil, workspacePreferencesStore: store)
        )
        let reload = expectation(forNotification: .homeHabitMutation, object: nil)

        settings.updateWeekStartsOn(.sunday)
        await fulfillment(of: [reload], timeout: 2)
        XCTAssertEqual(spy.calls, 1)

        // Another preference leaves streaks alone.
        store.update { $0.timelineWindDownHour = 21 }
        await recounter.recountIfNeeded()
        XCTAssertEqual(spy.calls, 1)
    }

    private var base: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    private func day(_ number: Int) -> Date { base.date(from: DateComponents(year: 2026, month: 8, day: number))! }
}

private final class HabitStreakRecountSpy: HabitStreakRecounting {
    private let count = LockedTestState(0)
    var calls: Int { count.read() }

    func execute(
        habitIDs: [UUID]?,
        referenceDate: Date,
        completion: @escaping @Sendable (Result<[HabitDefinitionRecord], Error>) -> Void
    ) {
        count.withValue { $0 += 1 }
        completion(.success([]))
    }
}
