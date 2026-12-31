import Foundation
import UIKit

extension NotificationGate {
    /// The app's gate, over the system center.
    static let shared: NotificationGate = {
        let gate = NotificationGate(
            center: SystemNotificationGateCenter(),
            store: .standard,
            refills: NotificationRefills.live
        )
        // Lives as long as the app, so the observer is never removed.
        _ = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: nil
        ) { _ in
            Task { await gate.appDidBecomeActive() }
        }
        return gate
    }()
}

/// How each owner schedules its notifications again. Focus has none: its
/// session is synchronized whenever it changes or the app returns to it.
enum NotificationRefills {
    static let live: [NotificationOwner: NotificationGate.Refill] = [
        .tasks: { reconcileTasks() },
        .rituals: { reconcileTasks() },
        .habits: {
            await HabitReminderCoordinator.shared.reconcile(requestingPermission: false)
            return true
        },
        .medication: { await rescheduleMedication() },
        .trackers: { await rescheduleTrackers() },
        .routines: { await RoutineReminderScheduler.shared.reschedule() },
        .fasting: { await rescheduleFasting() },
        .focus: { await FocusNotificationFallbackCoordinator.shared.reschedule() }
    ]

    private static func reconcileTasks() -> Bool {
        guard let orchestrator = NotificationCoordinator.orchestrator else { return false }
        orchestrator.reconcile(reason: "notification_room")
        return true
    }

    private static func rescheduleMedication() async -> Bool {
        let start = Date().addingTimeInterval(-2 * 86_400)
        guard let repository = LLMContextRepositoryFactory.phaseIIRepository,
              let medications = try? await repository.fetchMedications(),
              let schedules = try? await repository.fetchMedicationSchedules(medicationID: nil),
              let doses = try? await repository.fetchMedicationEvents(from: start, to: .distantFuture) else { return false }
        for medication in medications {
            for schedule in schedules where schedule.medicationID == medication.id {
                await MedicationReminderCoordinator.shared.synchronize(medication: medication, schedule: schedule)
            }
        }
        for dose in doses where MedicationDoseReminder.request(for: dose) != nil {
            await MedicationDoseReminder.synchronize(dose)
        }
        return true
    }

    private static func rescheduleTrackers() async -> Bool {
        guard let trackers = try? await LLMContextRepositoryFactory.phaseIIRepository?.fetchTrackers() else { return false }
        for tracker in trackers {
            await TrackerReminderCoordinator.shared.synchronize(tracker)
        }
        return true
    }

    private static func rescheduleFasting() async -> Bool {
        guard let sessions = try? await LLMContextRepositoryFactory.phaseIIRepository?.fetchFastingSessions(limit: 20) else {
            return false
        }
        for session in sessions where session.endedAt == nil {
            await FastingReminderScheduler.synchronize(session)
        }
        return true
    }
}
