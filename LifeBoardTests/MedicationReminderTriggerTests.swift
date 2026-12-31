import UserNotifications
import XCTest
@testable import LifeBoard

final class MedicationReminderTriggerTests: XCTestCase {
    func testEveryDayDoseUsesOneDailyTrigger() async throws {
        let center = FakeGateCenter()
        let (medication, schedule) = makeDose(at: 9 * 60)

        await replace(medication, schedule, in: NotificationGate(center: center))

        XCTAssertEqual(center.ids, ["lifeboard.medication.\(schedule.id.uuidString).daily"])
        let request = try XCTUnwrap(center.notifications.first?.request)
        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertTrue(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.hour, 9)
        XCTAssertEqual(trigger.dateComponents.minute, 0)
        XCTAssertNil(trigger.dateComponents.weekday)
        XCTAssertEqual(request.content.title, "Medication")
        XCTAssertTrue(request.content.body.hasPrefix("Due "))
        XCTAssertFalse(request.content.body.contains(medication.name))
    }

    func testSwitchingRemovesTheOldWeekdayTriggers() async {
        var (medication, schedule) = makeDose(at: 9 * 60)
        let prefix = "lifeboard.medication.\(schedule.id.uuidString)"
        let other = "lifeboard.medication.\(UUID().uuidString).3"
        let old = ((1...7).map { "\(prefix).\($0)" } + [other]).map { identifier in
            GatedNotification(
                identifier: identifier,
                content: UNMutableNotificationContent(),
                trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 9, weekday: 3), repeats: true)
            )
        }
        let center = FakeGateCenter(old)
        let gate = NotificationGate(center: center)

        await replace(medication, schedule, in: gate)
        XCTAssertEqual(Set(center.ids), ["\(prefix).daily", other])

        schedule.weekdays = [2, 4]
        await replace(medication, schedule, in: gate)
        XCTAssertEqual(Set(center.ids), ["\(prefix).2", "\(prefix).4", other])

        medication.isArchived = true
        await replace(medication, schedule, in: gate)
        XCTAssertEqual(center.ids, [other])
    }

    func testThreeMedicinesThreeTimesDailyUseNineSlots() async {
        let center = FakeGateCenter()
        let gate = NotificationGate(center: center)
        for _ in 0..<3 {
            let medication = MedicationDefinitionValue(name: "Private name")
            for hour in [8, 14, 20] {
                await replace(medication, makeSchedule(for: medication, at: hour * 60), in: gate)
            }
        }

        XCTAssertEqual(center.ids.count, 9)
        let budget = center.notifications.map { $0.budgetRequest(now: Date()) }
        XCTAssertTrue(budget.allSatisfy { $0.repeats && $0.owner == .medication && $0.fireDate != nil })
        XCTAssertEqual(NotificationBudgetPlanner.plan(requests: budget, now: Date()).keep.count, 9)
        let deferred = await gate.deferredRequests
        XCTAssertTrue(deferred.isEmpty)
    }

    private func replace(
        _ medication: MedicationDefinitionValue,
        _ schedule: MedicationScheduleValue,
        in gate: NotificationGate
    ) async {
        await MedicationScheduleReminder.replace(medication: medication, schedule: schedule, in: gate)
    }

    private func makeDose(at minutes: Int) -> (MedicationDefinitionValue, MedicationScheduleValue) {
        let medication = MedicationDefinitionValue(name: "Private name")
        return (medication, makeSchedule(for: medication, at: minutes))
    }

    private func makeSchedule(for medication: MedicationDefinitionValue, at minutes: Int) -> MedicationScheduleValue {
        .init(medicationID: medication.id, windowStartMinutes: minutes, windowEndMinutes: minutes + 60)
    }
}
