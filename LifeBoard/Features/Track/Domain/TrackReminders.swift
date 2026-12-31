import Foundation
import UserNotifications

/// What Track reminders say. Medicine names never appear, and a sensitive
/// tracker's name never appears: a notification shows on a locked screen.
enum TrackReminderContent {
    static func tracker(_ tracker: TrackerDefinitionValue) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = tracker.effectivePrivacyClass == .sensitive
            ? String(localized: "Tracker reminder")
            : tracker.title
        content.body = String(localized: "Log today’s entry.")
        content.threadIdentifier = "lifeboard.trackers"
        content.sound = .default
        content.userInfo = ["trackerID": tracker.id.uuidString]
        return content
    }

    static func medication(_ request: MedicationReminderRequest, medicationID: UUID) -> UNMutableNotificationContent {
        let time = Calendar.current.date(
            bySettingHour: request.hour, minute: request.minute, second: 0, of: Date()
        ) ?? Date()
        return medication(id: medicationID, dueAt: time)
    }

    static func medication(id: UUID, dueAt date: Date) -> UNMutableNotificationContent {
        let time = date.formatted(date: .omitted, time: .shortened)
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Medication")
        content.body = String(localized: "Due \(time)")
        content.sound = .default
        content.threadIdentifier = "lifeboard.medication"
        content.categoryIdentifier = NotificationReplyCategory.medication.identifier
        content.userInfo = ["medicationID": id.uuidString]
        return content
    }
}

/// Where one-time dose reminders are scheduled. Tests supply their own.
protocol MedicationReminderCenter: Sendable {
    func remove(identifier: String)
    func add(_ request: UNNotificationRequest) async
}

struct SystemMedicationReminderCenter: MedicationReminderCenter {
    func remove(identifier: String) {
        NotificationGate.shared.submitRemoval(ids: [identifier])
    }

    func add(_ request: UNNotificationRequest) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { return }
        await NotificationGate.shared.replace(owner: .medication, ids: [request.identifier], with: [.init(request)])
    }
}

/// The repeating notifications for one dose time.
enum MedicationScheduleReminder {
    /// Replaces the dose time's notifications in either form, daily or weekly.
    static func replace(
        medication: MedicationDefinitionValue,
        schedule: MedicationScheduleValue,
        in gate: NotificationGate
    ) async {
        let notifications = MedicationReminderPolicy.requests(medication: medication, schedule: schedule).map { value in
            GatedNotification(
                identifier: value.identifier,
                content: TrackReminderContent.medication(value, medicationID: medication.id),
                trigger: UNCalendarNotificationTrigger(
                    dateMatching: DateComponents(hour: value.hour, minute: value.minute, weekday: value.weekday),
                    repeats: true
                )
            )
        }
        await gate.replace(
            owner: .medication,
            ids: MedicationReminderPolicy.identifiers(for: schedule.id),
            with: notifications
        )
    }
}

/// The single notification for a dose that was snoozed or moved. Other doses
/// are covered by the schedule's repeating reminders.
enum MedicationDoseReminder {
    static func identifier(for doseID: UUID) -> String {
        "lifeboard.medication.dose.\(doseID.uuidString)"
    }

    static func request(for dose: MedicationEventValue, now: Date = Date()) -> UNNotificationRequest? {
        let date = dose.status == .rescheduled ? dose.scheduledAt : MedicationDoseSchedule.snoozedUntil(dose)
        guard let date, date > now else { return nil }
        return UNNotificationRequest(
            identifier: identifier(for: dose.id),
            content: TrackReminderContent.medication(id: dose.medicationID, dueAt: dose.scheduledAt),
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSince(now), repeats: false)
        )
    }

    /// Replaces the dose's reminder, or clears it once the dose needs none.
    static func synchronize(
        _ dose: MedicationEventValue,
        in center: any MedicationReminderCenter = SystemMedicationReminderCenter()
    ) async {
        center.remove(identifier: identifier(for: dose.id))
        guard let pending = request(for: dose) else { return }
        await center.add(pending)
    }
}

/// Reminders repeat as they were first scheduled. Ones set by earlier versions
/// can carry names, or use seven weekly triggers for a daily dose, so they are
/// scheduled again once.
enum TrackReminderPrivacyRefresh {
    static let defaultsKey = "lifeboard.track.reminderPrivacy.v3"

    static func runOnce(repository: any PhaseIIRepository) async throws {
        guard UserDefaults.standard.bool(forKey: defaultsKey) == false else { return }
        let medications = try await repository.fetchMedications()
        let schedules = try await repository.fetchMedicationSchedules(medicationID: nil)
        let trackers = try await repository.fetchTrackers()
        for medication in medications {
            for schedule in schedules where schedule.medicationID == medication.id {
                await MedicationReminderCoordinator.shared.synchronize(medication: medication, schedule: schedule)
            }
        }
        // Convert all older seven-trigger daily schedules, including standard trackers.
        for tracker in trackers {
            await TrackerReminderCoordinator.shared.synchronize(tracker)
        }
        UserDefaults.standard.set(true, forKey: defaultsKey)
    }
}
