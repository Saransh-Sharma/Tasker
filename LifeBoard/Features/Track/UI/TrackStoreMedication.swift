import Foundation
import LifeBoardUI

/// The last dose logged from its card, and what the receipt says about it.
struct MedicationDoseReceipt {
    let dose: MedicationEventValue
    let presentation: ActionReceiptPresentation

    init?(_ dose: MedicationEventValue) {
        guard let date = dose.resolvedAt else { return nil }
        let time = date.formatted(date: .omitted, time: .shortened)
        let message: String
        switch dose.status {
        case .taken: message = String(localized: "Taken \(time)")
        case .skipped: message = String(localized: "Skipped \(time)")
        case .snoozed: message = String(localized: "Snoozed until \(time)")
        case .scheduled, .unresolved, .rescheduled: return nil
        }
        self.dose = dose
        presentation = ActionReceiptPresentation(message: message)
    }
}

extension TrackStore {
    /// Today's and yesterday's doses still to log, newest first, with any that
    /// are snoozed.
    func openDoses(for medicationID: UUID, now: Date = Date(), calendar: Calendar = .current) -> [MedicationEventValue] {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        return medicationEvents
            .filter { event in
                event.medicationID == medicationID
                    && event.scheduledAt >= yesterday
                    && (MedicationDoseSchedule.isOpen(event)
                        || MedicationDoseSchedule.snoozedUntil(event).map { $0 > now } == true)
            }
            .sorted { $0.scheduledAt > $1.scheduledAt }
    }

    /// When the next dose is, for a medication with nothing to log now.
    func nextDoseText(for medication: MedicationDefinitionValue, now: Date = Date()) -> String? {
        medicationSchedules
            .filter { $0.medicationID == medication.id }
            .compactMap { MedicationDoseSchedule.nextDose(for: $0, of: medication, after: now, existing: medicationEvents) }
            .map(\.scheduledAt)
            .min()
            .map { MedicationDoseSchedule.nextDoseText($0, now: now) }
    }

    func saveMedication(
        _ medication: MedicationDefinitionValue,
        schedule: MedicationScheduleValue
    ) async {
        do {
            try medicationService.validateSchedule(schedule)
            try await medicationService.saveDefinition(medication)
            try await medicationService.saveSchedule(schedule)
            await MedicationReminderCoordinator.shared.synchronize(medication: medication, schedule: schedule)
            try await MedicationDoseLog(repository: repository).openNextDose(for: schedule, of: medication)
            await load()
        } catch { errorMessage = TrackFoundationStore.readableFailure(error) }
    }

    func archiveMedication(_ medication: MedicationDefinitionValue) async {
        var value = medication
        value.isArchived = true
        value.updatedAt = Date()
        do {
            try await medicationService.archiveDefinition(value)
            await cancelReminders(for: value)
            await load()
        } catch { errorMessage = TrackFoundationStore.readableFailure(error) }
    }

    func deleteMedication(_ medication: MedicationDefinitionValue) async {
        var archived = medication
        archived.isArchived = true
        do {
            await cancelReminders(for: archived)
            try await medicationService.deleteDefinition(id: medication.id)
            await load()
        } catch { errorMessage = TrackFoundationStore.readableFailure(error) }
    }

    /// Logs today's open dose, or a dose now when none is open.
    func resolveMedication(_ medication: MedicationDefinitionValue, status: MedicationEventStatus) async {
        if let dose = openDoses(for: medication.id).last(where: { Calendar.current.isDateInToday($0.scheduledAt) }) {
            await resolveMedication(medication, event: dose, status: status)
            return
        }
        guard status != .snoozed else {
            errorMessage = String(localized: "No dose due.")
            return
        }
        let now = Date()
        let dose = MedicationEventValue(medicationID: medication.id, scheduledAt: now, status: status, resolvedAt: now)
        do {
            try await MedicationDoseLog(repository: repository).save(dose, replacing: nil)
            FirstLightCommitment.recordDose(dose, previous: nil)
            Haptic.commit.play()
            await load()
        } catch { errorMessage = TrackFoundationStore.readableFailure(error) }
    }

    func resolveMedication(
        _ medication: MedicationDefinitionValue,
        event: MedicationEventValue,
        status: MedicationEventStatus
    ) async {
        let updated = MedicationDoseSchedule.resolved(event, as: status)
        do {
            try await applyCorrection(previous: .medication(event), corrected: .medication(updated))
            FirstLightCommitment.recordDose(updated, previous: event)
            Haptic.commit.play()
            doseReceipt = MedicationDoseReceipt(updated)
            await load()
        } catch {
            Haptic.fail.play()
            errorMessage = TrackFoundationStore.readableFailure(error)
        }
    }

    func undoDose(_ receipt: MedicationDoseReceipt) async {
        guard let correction = activeCorrection(domain: .medication, sourceID: receipt.dose.id) else {
            errorMessage = String(localized: "Couldn’t undo dose.")
            return
        }
        await undoCorrection(correction)
    }

    func correctMedicationEvent(
        _ event: MedicationEventValue,
        status: MedicationEventStatus,
        scheduledAt: Date,
        resolvedAt: Date?,
        note: String?
    ) async {
        var corrected = MedicationDoseSchedule.resolved(event, as: status)
        corrected.scheduledAt = scheduledAt
        switch status {
        case .scheduled, .unresolved: break
        case .snoozed: if event.status == .snoozed { corrected.resolvedAt = event.resolvedAt }
        case .taken, .skipped, .rescheduled: corrected.resolvedAt = resolvedAt ?? corrected.resolvedAt
        }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        corrected.note = trimmed.isEmpty ? nil : trimmed
        do {
            try await applyCorrection(previous: .medication(event), corrected: .medication(corrected))
            doseReceipt = nil
            await load()
        } catch { errorMessage = TrackFoundationStore.readableFailure(error) }
    }

    private func cancelReminders(for archived: MedicationDefinitionValue) async {
        for schedule in medicationSchedules where schedule.medicationID == archived.id {
            await MedicationReminderCoordinator.shared.synchronize(medication: archived, schedule: schedule)
        }
        // A dose moved past midnight is not in today's list, so look ahead.
        let start = Date().addingTimeInterval(-2 * 86_400)
        let events = (try? await repository.fetchMedicationEvents(from: start, to: .distantFuture)) ?? medicationEvents
        for event in events where event.medicationID == archived.id {
            SystemMedicationReminderCenter().remove(identifier: MedicationDoseReminder.identifier(for: event.id))
        }
    }
}

extension FirstLightCommitment {
    static func countsAsDose(_ status: MedicationEventStatus, previous: MedicationEventStatus?) -> Bool {
        status == .taken && previous != .taken
    }

    @MainActor
    static func recordDose(_ updated: MedicationEventValue, previous: MedicationEventValue?) {
        guard countsAsDose(updated.status, previous: previous?.status) else { return }
        record(.dose)
    }
}
