import LifeBoardDomain
import UserNotifications
import XCTest
@testable import LifeBoard

/// Reminders stop after three unopened days and start again on return.
final class ReminderPauseTests: XCTestCase {
    private let calendar = Calendar.current
    private let habit = "lifeboard.habit.a"

    /// Tuesday, January 1, 2030 is day 1. The gate must be told the same time.
    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2030, month: 1, day: day, hour: hour))!
    }

    private func repeating(_ id: String, hour: Int, weekday: Int? = nil) -> GatedNotification {
        let content = UNMutableNotificationContent()
        content.title = "Read"
        return GatedNotification(
            identifier: id, content: content,
            trigger: UNCalendarNotificationTrigger(
                dateMatching: DateComponents(hour: hour, minute: 0, weekday: weekday), repeats: true
            )
        )
    }

    private func dated(_ id: String, _ date: Date) -> GatedNotification {
        GatedNotification(
            identifier: id, content: UNMutableNotificationContent(),
            trigger: UNCalendarNotificationTrigger(
                dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date), repeats: false
            )
        )
    }

    private func firingDays(_ notifications: [GatedNotification]) -> [Int] {
        notifications.compactMap { ($0.request.trigger as? UNCalendarNotificationTrigger)?.dateComponents.day }.sorted()
    }

    func testThreeUnopenedDaysThenOneLastNote() throws {
        let left = at(1, 12)
        let pending = [
            repeating("\(habit).daily", hour: 20),
            repeating("lifeboard.tracker.b.5", hour: 9, weekday: 5), // Thursday, day 3
            repeating("lifeboard.tracker.c.2", hour: 9, weekday: 2), // Monday, day 7
            dated("lifeboard.habit.d.next.0", at(3, 9)),
            dated("lifeboard.habit.d.next.1", at(6, 9)),
        ]
        let plan = try XCTUnwrap(ReminderPausePolicy.plan(pending: pending, leftAt: left, now: left, calendar: calendar))

        let habits = try XCTUnwrap(plan.changes[.habits]), trackers = try XCTUnwrap(plan.changes[.trackers])
        XCTAssertEqual(habits.removed, ["\(habit).daily", "lifeboard.habit.d.next.1"])
        XCTAssertEqual(firingDays(habits.added), [1, 2, 3, 4], "Tonight and three unopened days")
        XCTAssertEqual(habits.added.map(\.request.identifier), [3, 4, 5, 6].map { "\(habit).\($0)" })
        XCTAssertEqual(trackers.removed, ["lifeboard.tracker.b.5", "lifeboard.tracker.c.2"])
        XCTAssertEqual(firingDays(trackers.added), [3])
        XCTAssertTrue((habits.added + trackers.added).allSatisfy { $0.request.trigger?.repeats == false })

        let note = try XCTUnwrap(plan.note)
        XCTAssertEqual(note.request.content.title, "Reminders paused")
        XCTAssertEqual(note.request.content.interruptionLevel, .passive)
        XCTAssertNil(note.request.content.sound)
        XCTAssertTrue(note.request.content.body.contains("habit and tracker"))
        XCTAssertEqual(firingDays([note]), [5])
    }

    func testMedicineAndTaskRemindersKeepGoing() {
        let left = at(1, 12)
        let pending = [
            repeating("lifeboard.medication.a.1", hour: 9),
            dated("task.reminder.1", at(20, 9)),
            dated("daily.morning.20300102", at(2, 8)),
        ]
        XCTAssertNil(ReminderPausePolicy.plan(pending: pending, leftAt: left, now: left, calendar: calendar))
    }

    func testOpeningTheAppBringsThemBack() async {
        let left = at(1, 12)
        let center = FakeGateCenter([repeating("\(habit).daily", hour: 20), repeating("lifeboard.medication.a.1", hour: 9)])
        let gate = NotificationGate(center: center, now: { left })
        let leftAt = LockedTestState<Date?>(nil)
        let daily = repeating("\(habit).daily", hour: 20)
        let ids = HabitReminderIDs.all(habit)
        let pause = ReminderPause(
            gate: gate,
            record: .init(load: { leftAt.read() }, save: { date in leftAt.withValue { $0 = date } }),
            reschedule: {
                await gate.replace(owner: .habits, ids: ids, with: [daily])
                return true
            }
        )

        await pause.appLeft(at: left)
        XCTAssertEqual(
            center.ids,
            [3, 4, 5, 6].map { "\(habit).\($0)" } + ["lifeboard.medication.a.1", ReminderPausePolicy.noteID]
        )
        XCTAssertEqual(leftAt.read(), left)

        await pause.appOpened()
        XCTAssertEqual(center.ids, ["\(habit).daily", "lifeboard.medication.a.1"])
        XCTAssertNil(leftAt.read())
    }
}

/// What `HabitReminderPolicy.identifiers(for:)` clears, for a short test id.
private enum HabitReminderIDs {
    static func all(_ prefix: String) -> [String] { ["\(prefix).daily"] + (1...7).map { "\(prefix).\($0)" } }
}
