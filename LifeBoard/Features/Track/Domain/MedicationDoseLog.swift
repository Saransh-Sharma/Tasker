import Foundation

/// Writes doses, and keeps the remaining count and the dose's reminder in step
/// with them. Every Track surface saves a dose through here.
struct MedicationDoseLog: Sendable {
    let repository: any PhaseIIRepository
    var reminders: any MedicationReminderCenter = SystemMedicationReminderCenter()

    /// Saves `event` over `previous`. Pass the value being replaced so Undo
    /// can put a taken dose back into the remaining count.
    func save(_ event: MedicationEventValue, replacing previous: MedicationEventValue?) async throws {
        guard let medication = try await repository.fetchMedications().first(where: { $0.id == event.medicationID }) else {
            throw MedicationScheduleServiceError.eventOutsideActiveRange
        }
        let service = MedicationScheduleService(repository: repository)
        try await service.saveEvent(medication: medication, event: event)
        if let remaining = MedicationDoseSchedule.remaining(of: medication, from: previous?.status, to: event.status) {
            do {
                _ = try await service.updateRefill(medication: medication, remaining: remaining)
            } catch {
                if let previous { try? await service.saveEvent(medication: medication, event: previous) }
                throw error
            }
        }
        await MedicationDoseReminder.synchronize(event, in: reminders)
    }

    /// Opens the next dose after a schedule is saved. The day's dose moves with
    /// an edited time while it is open, and stays put once it is logged.
    func openNextDose(
        for schedule: MedicationScheduleValue,
        of medication: MedicationDefinitionValue,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async throws {
        guard var dose = MedicationDoseSchedule.nextDose(for: schedule, of: medication, after: now, calendar: calendar) else { return }
        let start = calendar.startOfDay(for: dose.scheduledAt)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let sameDay = try await repository.fetchMedicationEvents(from: start, to: end)
            .filter { $0.medicationID == medication.id }
        let existing = sameDay.first { $0.id == dose.id } ?? sameDay.first { $0.status == .scheduled }
        if let existing {
            guard MedicationDoseSchedule.isOpen(existing) || existing.status == .snoozed else { return }
            dose.id = existing.id
            dose.note = existing.note
        }
        try await save(dose, replacing: existing)
    }

    /// Creates the doses due today and yesterday that are missing, and returns
    /// snoozed doses whose time has passed. A failure is logged rather than
    /// thrown, so it cannot stop the rest of Track from loading.
    func bringUpToDate(now: Date = Date(), calendar: Calendar = .current) async {
        do {
            try await TrackReminderPrivacyRefresh.runOnce(repository: repository)
            let medications = try await repository.fetchMedications()
            let today = calendar.startOfDay(for: now)
            guard medications.isEmpty == false,
                  let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
                  let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return }
            let schedules = try await repository.fetchMedicationSchedules(medicationID: nil)
            let events = try await repository.fetchMedicationEvents(from: yesterday, to: tomorrow)

            for event in events {
                // Snooze used to leave the original behind and add a copy. The
                // copy is the live dose, so the original stays closed.
                let hasOldCopy = events.contains { $0.note == "Rescheduled from \(event.id.uuidString)" }
                guard hasOldCopy == false,
                      let dose = MedicationDoseSchedule.returned(event, now: now) else { continue }
                try await repository.saveMedicationEvent(dose)
            }

            var missing: [MedicationEventValue] = []
            for medication in medications {
                for schedule in schedules where schedule.medicationID == medication.id {
                    for day in [yesterday, today] {
                        missing += MedicationDoseSchedule.dueDoses(
                            for: schedule, of: medication, on: day, existing: events, calendar: calendar
                        )
                    }
                }
            }
            guard missing.isEmpty == false else { return }
            // A dose can be moved to a day outside the window above. Saving
            // over it would undo that, so look for its ID everywhere.
            let known = Set(try await repository.fetchMedicationEvents(from: .distantPast, to: .distantFuture).map(\.id))
            for dose in missing where known.contains(dose.id) == false {
                try await repository.saveMedicationEvent(dose)
            }
        } catch {
            logError(event: "medication_doses_not_updated", message: error.localizedDescription)
        }
    }
}
