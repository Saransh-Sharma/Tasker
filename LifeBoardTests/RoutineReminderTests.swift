import UserNotifications
import XCTest
@testable import LifeBoard

@MainActor
final class RoutineReminderTests: XCTestCase {
    func testTimedRoutineGetsOneReminderAndAnyTimeGetsNone() async throws {
        let center = FakeGateCenter()
        let scheduler = makeScheduler(center)
        let timed = makeRoutine("Morning")
        let anyTime = makeRoutine("Stretch")

        await scheduler.synchronize(routines: [timed, anyTime], schedules: [
            schedule(timed, daypart: .morning, minutes: 7 * 60 + 30),
            schedule(anyTime, daypart: nil, minutes: 9 * 60)
        ], runs: [])

        XCTAssertEqual(center.ids, ["lifeboard.routine.\(timed.id.uuidString).daily"])
        let request = try XCTUnwrap(center.notifications.first?.request)
        XCTAssertEqual(request.content.title, "Morning")
        XCTAssertEqual(request.content.threadIdentifier, "lifeboard.routines")
        XCTAssertEqual(request.content.body, "3 steps · \(LifeBoardDuration.text(minutes: 12))")
        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertTrue(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.hour, 7)
        XCTAssertEqual(trigger.dateComponents.minute, 30)
        XCTAssertNil(trigger.dateComponents.weekday)
        XCTAssertEqual(center.notifications.first?.budgetRequest(now: Date()).owner, .routines)
    }

    func testAChangeReplacesTheReminderAndArchivingRemovesIt() async throws {
        let center = FakeGateCenter()
        let scheduler = makeScheduler(center)
        var routine = makeRoutine("Morning")
        await scheduler.synchronize(
            routines: [routine], schedules: [schedule(routine, daypart: .morning, minutes: 480)], runs: []
        )
        let daily = "lifeboard.routine.\(routine.id.uuidString).daily"
        await scheduler.synchronize(
            routines: [routine], schedules: [schedule(routine, daypart: .morning, minutes: 480)], runs: []
        )
        XCTAssertEqual(center.addCount(of: daily), 1, "An unchanged routine is left alone")

        let weekdays = schedule(routine, daypart: .morning, minutes: 540, weekdays: [2, 4])
        await scheduler.synchronize(routines: [routine], schedules: [weekdays], runs: [])
        let prefix = "lifeboard.routine.\(routine.id.uuidString)"
        XCTAssertEqual(center.ids, ["\(prefix).2", "\(prefix).4"])

        routine.isArchived = true
        await scheduler.synchronize(routines: [routine], schedules: [weekdays], runs: [])
        XCTAssertTrue(center.ids.isEmpty)
    }

    func testARunBeforeTheTimeDropsOnlyTodaysReminder() async throws {
        let center = FakeGateCenter()
        let scheduler = makeScheduler(center)
        let routine = makeRoutine("Morning")
        let calendar = Calendar.current
        let day = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())))
        let seven = try XCTUnwrap(calendar.date(bySettingHour: 7, minute: 0, second: 0, of: day))
        let schedules = [schedule(routine, daypart: .morning, minutes: 8 * 60)]
        let prefix = "lifeboard.routine.\(routine.id.uuidString)"
        await scheduler.synchronize(routines: [routine], schedules: schedules, runs: [], now: { seven })
        XCTAssertEqual(center.ids, ["\(prefix).daily"])

        var run = DefaultRoutineExecutionService().begin(routine, at: seven)
        run.status = .completed
        await scheduler.synchronize(routines: [routine], schedules: schedules, runs: [run], now: { seven })

        let today = calendar.component(.weekday, from: seven)
        let others = Set(1...7).subtracting([today]).map { "\(prefix).\($0)" }
        XCTAssertEqual(Set(center.ids), Set(others + ["\(prefix).next"]))
        let next = try XCTUnwrap(center.notifications.first { $0.request.identifier.hasSuffix(".next") })
        let trigger = try XCTUnwrap(next.request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertFalse(trigger.repeats)
        let nextWeek = try XCTUnwrap(calendar.date(byAdding: .day, value: 7, to: seven))
        XCTAssertEqual(trigger.dateComponents.day, calendar.component(.day, from: nextWeek))
        XCTAssertEqual(trigger.dateComponents.hour, 8)

        // The next day it repeats every day again.
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: seven))
        await scheduler.synchronize(routines: [routine], schedules: schedules, runs: [run], now: { tomorrow })
        XCTAssertEqual(center.ids, ["\(prefix).daily"])
    }

    func testAReminderOpensItsRoutine() {
        let routine = makeRoutine("Morning")
        let reminder = RoutineReminder.all(
            routines: [routine], schedules: [schedule(routine, daypart: .morning, minutes: 480)]
        ).first
        XCTAssertEqual(
            reminder.flatMap { NotificationSubjectLink.url(from: $0.notification.request.content.userInfo) }?.absoluteString,
            "lifeboard://routine/\(routine.id.uuidString)"
        )
        XCTAssertEqual(reminder.map { NotificationOwner(identifier: $0.identifier) }, .routines)
    }

    private func makeScheduler(_ center: FakeGateCenter) -> RoutineReminderScheduler {
        RoutineReminderScheduler(gate: NotificationGate(center: center), isAllowed: { true })
    }

    private func makeRoutine(_ title: String) -> RoutineDefinition {
        RoutineDefinition(title: title, steps: [
            .init(title: "Check in", kind: .checkIn, ordinal: 0),
            .init(title: "Stretch", kind: .timer, ordinal: 1, duration: 5 * 60),
            .init(title: "Read", kind: .timer, ordinal: 2, duration: 7 * 60)
        ])
    }

    private func schedule(
        _ routine: RoutineDefinition,
        daypart: ResolvedDaypart?,
        minutes: Int,
        weekdays: Set<Int> = Set(1...7)
    ) -> RoutineSchedule {
        RoutineSchedule(routineID: routine.id, weekdays: weekdays, daypart: daypart, reminderTimeMinutes: minutes)
    }
}
