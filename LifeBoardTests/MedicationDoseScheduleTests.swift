import UserNotifications
import XCTest
@testable import LifeBoard

final class MedicationDoseScheduleTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        return calendar
    }()

    func testADailyMedicationHasADoseOnDaysTwoToEight() throws {
        let added = try date(day: 1, hour: 7)
        let (medication, schedule) = makeDaily(added: added)
        var events: [MedicationEventValue] = []

        for day in 1...8 {
            let doses = MedicationDoseSchedule.dueDoses(
                for: schedule, of: medication, on: try date(day: day, hour: 12), existing: events, calendar: calendar
            )
            XCTAssertEqual(doses.map(\.scheduledAt), [try date(day: day, hour: 8)], "Day \(day)")
            XCTAssertEqual(doses.map(\.status), [.scheduled])
            events += doses
        }
        XCTAssertEqual(Set(events.map(\.id)).count, 8)
    }

    func testNoDoseIsDueFromBeforeTheMedicationWasAdded() throws {
        let (medication, schedule) = makeDaily(added: try date(day: 2, hour: 12))
        for day in 1...2 {
            XCTAssertTrue(MedicationDoseSchedule.dueDoses(
                for: schedule, of: medication, on: try date(day: day, hour: 13), existing: [], calendar: calendar
            ).isEmpty)
        }
    }

    func testGeneratingTwiceAddsNothing() async throws {
        let (medication, schedule) = makeDaily(added: try date(day: 1, hour: 7))
        let day = try date(day: 3, hour: 12)
        let first = MedicationDoseSchedule.dueDoses(for: schedule, of: medication, on: day, existing: [], calendar: calendar)
        XCTAssertEqual(first.count, 1)
        XCTAssertTrue(MedicationDoseSchedule.dueDoses(
            for: schedule, of: medication, on: day, existing: first, calendar: calendar
        ).isEmpty)

        // A logged dose must not come back when the schedule's time changes.
        var edited = schedule
        edited.windowStartMinutes = 20 * 60
        let taken = first.map { MedicationDoseSchedule.resolved($0, as: .taken, at: day) }
        XCTAssertTrue(MedicationDoseSchedule.dueDoses(
            for: edited, of: medication, on: day, existing: taken, calendar: calendar
        ).isEmpty)

        let repository = try await TrackTestRepository.make()
        try await repository.saveMedication(medication)
        try await repository.saveMedicationSchedule(schedule)
        let log = MedicationDoseLog(repository: repository)
        await log.bringUpToDate(now: day, calendar: calendar)
        await log.bringUpToDate(now: day, calendar: calendar)
        let events = try await repository.fetchMedicationEvents(from: .distantPast, to: .distantFuture)
        XCTAssertEqual(events.map(\.scheduledAt), [try date(day: 2, hour: 8), try date(day: 3, hour: 8)])
    }

    func testSnoozeKeepsTheDoseAndReturnsIt() async throws {
        let (medication, schedule) = makeDaily(added: try date(day: 1, hour: 7))
        let now = try date(day: 1, hour: 9)
        let repository = try await TrackTestRepository.make()
        try await repository.saveMedication(medication)
        try await repository.saveMedicationSchedule(schedule)
        let log = MedicationDoseLog(repository: repository)
        await log.bringUpToDate(now: now, calendar: calendar)
        let opened = try await repository.fetchMedicationEvents(from: .distantPast, to: .distantFuture)
        let dose = try XCTUnwrap(opened.first)

        let snoozed = MedicationDoseSchedule.resolved(dose, as: .snoozed, at: now)
        try await repository.saveMedicationEvent(snoozed)
        XCTAssertEqual(snoozed.id, dose.id)
        XCTAssertEqual(snoozed.scheduledAt, dose.scheduledAt)
        XCTAssertEqual(MedicationDoseSchedule.snoozedUntil(snoozed), now.addingTimeInterval(15 * 60))
        XCTAssertNil(snoozed.note)
        let request = try XCTUnwrap(MedicationDoseReminder.request(for: snoozed, now: now))
        XCTAssertEqual((request.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval, 15 * 60)

        await log.bringUpToDate(now: now.addingTimeInterval(14 * 60), calendar: calendar)
        let waiting = try await repository.fetchMedicationEvents(from: .distantPast, to: .distantFuture)
        XCTAssertEqual(waiting, [snoozed])

        await log.bringUpToDate(now: now.addingTimeInterval(15 * 60), calendar: calendar)
        let returned = try await repository.fetchMedicationEvents(from: .distantPast, to: .distantFuture)
        XCTAssertEqual(returned, [dose], "The same dose is due again, with no second record")
    }

    func testMovingADoseLaterSchedulesOneReminder() async throws {
        let (log, center, dose) = try await makeOpenDose()
        let snoozed = MedicationDoseSchedule.resolved(dose, as: .snoozed)
        try await log.save(snoozed, replacing: dose)
        XCTAssertEqual(center.pending.count, 1)

        let moved = move(snoozed)
        try await log.save(moved, replacing: snoozed)
        XCTAssertEqual(center.pending.map(\.identifier), [MedicationDoseReminder.identifier(for: dose.id)])
        let request = try XCTUnwrap(center.pending.first)
        XCTAssertEqual(request.content.title, "Medication")
        XCTAssertEqual(request.content.body, "Due \(moved.scheduledAt.formatted(date: .omitted, time: .shortened))")
        let trigger = try XCTUnwrap(request.trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertEqual(trigger.timeInterval, 60 * 60, accuracy: 30)
        XCTAssertFalse(trigger.repeats)

        // Moving an overdue dose still lands ahead of now.
        let now = Date()
        let overdue = MedicationEventValue(medicationID: dose.medicationID, scheduledAt: now.addingTimeInterval(-3 * 60 * 60))
        XCTAssertEqual(MedicationDoseSchedule.hourLater(overdue, now: now), now.addingTimeInterval(60 * 60))
    }

    func testLoggingCancelsIt() async throws {
        let (log, center, dose) = try await makeOpenDose()
        for status in [MedicationEventStatus.taken, .skipped] {
            let moved = move(dose)
            try await log.save(moved, replacing: dose)
            XCTAssertEqual(center.pending.count, 1)
            try await log.save(MedicationDoseSchedule.resolved(moved, as: status), replacing: moved)
            XCTAssertTrue(center.pending.isEmpty, "\(status)")
        }
    }

    func testNotificationNeverNamesTheMedicine() throws {
        let medication = MedicationDefinitionValue(name: "Zolmitriptan", dosageText: "2.5 mg")
        let schedule = MedicationScheduleValue(medicationID: medication.id, windowStartMinutes: 9 * 60, windowEndMinutes: 10 * 60)
        let dose = MedicationDoseSchedule.resolved(
            MedicationEventValue(medicationID: medication.id, scheduledAt: Date()), as: .snoozed
        )
        var contents: [UNNotificationContent] = MedicationReminderPolicy
            .requests(medication: medication, schedule: schedule)
            .map { TrackReminderContent.medication($0, medicationID: medication.id) }
        // An every-day dose is one daily trigger.
        XCTAssertEqual(contents.count, 1)
        contents.append(try XCTUnwrap(MedicationDoseReminder.request(for: dose)).content)
        contents.append(try XCTUnwrap(MedicationDoseReminder.request(for: move(dose))).content)

        for content in contents {
            XCTAssertEqual(content.title, "Medication")
            let text = "\(content.title) \(content.subtitle) \(content.body) \(content.userInfo)"
            XCTAssertFalse(text.contains(medication.name))
            XCTAssertFalse(text.contains("2.5 mg"))
        }
        let nine = try XCTUnwrap(Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()))
        XCTAssertEqual(contents.first?.body, "Due \(nine.formatted(date: .omitted, time: .shortened))")
    }

    @MainActor
    func testTakenLowersRemaining() async throws {
        let repository = try await TrackTestRepository.make()
        let added = Date().addingTimeInterval(-7 * 86_400)
        let medication = MedicationDefinitionValue(
            name: "Personal record", createdAt: added, updatedAt: added, refillQuantity: 30, refillRemaining: 10
        )
        try await repository.saveMedication(medication)
        try await repository.saveMedicationSchedule(.init(medicationID: medication.id, windowStartMinutes: 0, windowEndMinutes: 60))
        let store = TrackStore(repository: repository, correctionReceiptRepository: TrackTestRepository.makeReceipts())
        await store.load()
        XCTAssertEqual(store.openDoses(for: medication.id).count, 2, "Today's dose and yesterday's")
        let dose = try XCTUnwrap(store.openDoses(for: medication.id).first)

        await store.resolveMedication(medication, event: dose, status: .taken)
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(store.medications.first?.refillRemaining, 9)
        XCTAssertEqual(store.openDoses(for: medication.id).count, 1)

        // The receipt bar closes before its Undo task runs.
        let receipt = try XCTUnwrap(store.doseReceipt)
        let undo = _Concurrency.Task { await store.undoDose(receipt) }
        store.doseReceipt = nil
        await undo.value
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(store.medications.first?.refillRemaining, 10)
        XCTAssertEqual(store.openDoses(for: medication.id).count, 2)

        await store.resolveMedication(medication, event: dose, status: .skipped)
        XCTAssertEqual(store.medications.first?.refillRemaining, 10)
    }

    private func makeOpenDose() async throws -> (MedicationDoseLog, RecordingReminderCenter, MedicationEventValue) {
        let repository = try await TrackTestRepository.make()
        let medication = MedicationDefinitionValue(name: "Personal record")
        try await repository.saveMedication(medication)
        let center = RecordingReminderCenter()
        let dose = MedicationEventValue(medicationID: medication.id, scheduledAt: Date())
        return (MedicationDoseLog(repository: repository, reminders: center), center, dose)
    }

    private func move(_ dose: MedicationEventValue) -> MedicationEventValue {
        var moved = MedicationDoseSchedule.resolved(dose, as: .rescheduled)
        moved.scheduledAt = MedicationDoseSchedule.hourLater(dose)
        return moved
    }

    private func makeDaily(added: Date) -> (MedicationDefinitionValue, MedicationScheduleValue) {
        let medication = MedicationDefinitionValue(name: "Personal record", createdAt: added, updatedAt: added)
        return (medication, .init(medicationID: medication.id, windowStartMinutes: 8 * 60, windowEndMinutes: 9 * 60))
    }

    private func date(day: Int, hour: Int) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour)))
    }
}

/// Keeps one request per identifier, as the system center does.
private final class RecordingReminderCenter: MedicationReminderCenter, @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [String: UNNotificationRequest] = [:]

    var pending: [UNNotificationRequest] { lock.withLock { Array(requests.values) } }

    func remove(identifier: String) {
        lock.withLock { requests[identifier] = nil }
    }

    func add(_ request: UNNotificationRequest) async {
        lock.withLock { requests[request.identifier] = request }
    }
}
