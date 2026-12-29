import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// A medication's doses to log, and the receipt for the last one logged.
struct MedicationDoseRows: View {
    let medication: MedicationDefinitionValue
    let store: TrackStore
    let onPickTime: () -> Void

    var body: some View {
        let doses = store.openDoses(for: medication.id)
        VStack(alignment: .leading, spacing: 12) {
            if doses.isEmpty {
                let next = store.nextDoseText(for: medication)
                Label(next ?? String(localized: "No dose due"), systemImage: next == nil ? "checkmark.circle" : "clock")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(SemanticColorTokens.foundationSageInk))
            } else {
                ForEach(doses) { dose in
                    MedicationDoseRow(medication: medication, dose: dose, store: store, onPickTime: onPickTime)
                }
            }
            if let receipt = store.doseReceipt, receipt.dose.medicationID == medication.id {
                ReceiptBar(
                    receipt.presentation,
                    undo: { Task { await store.undoDose(receipt) } },
                    onDismiss: { store.doseReceipt = nil }
                )
                .accessibilityIdentifier("track.medication.receipt")
            }
        }
    }
}

private struct MedicationDoseRow: View {
    let medication: MedicationDefinitionValue
    let dose: MedicationEventValue
    let store: TrackStore
    let onPickTime: () -> Void

    private var snoozedUntil: Date? { MedicationDoseSchedule.snoozedUntil(dose) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(timing)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            HStack(spacing: 8) {
                logButton(String(localized: "Taken"), status: .taken)
                logButton(String(localized: "Skipped"), status: .skipped)
                if snoozedUntil == nil { moreMenu }
            }
        }
        .task(id: snoozedUntil) {
            guard let snoozedUntil else { return }
            try? await Task.sleep(for: .seconds(max(0, snoozedUntil.timeIntervalSinceNow) + 1))
            guard Task.isCancelled == false else { return }
            await store.load()
        }
    }

    private var timing: String {
        if let snoozedUntil {
            return String(localized: "Snoozed until \(snoozedUntil.formatted(date: .omitted, time: .shortened))")
        }
        let time = dose.scheduledAt.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(dose.scheduledAt)
            ? String(localized: "Due \(time)")
            : String(localized: "Due yesterday, \(time)")
    }

    private var moreMenu: some View {
        Menu {
            if Calendar.current.isDateInToday(dose.scheduledAt) {
                Button("Snooze 15 min") {
                    Task { await store.resolveMedication(medication, event: dose, status: .snoozed) }
                }
                Button("1 hr later") {
                    correct(to: .rescheduled, scheduledAt: MedicationDoseSchedule.hourLater(dose))
                }
            }
            Button("Leave open") { correct(to: .unresolved, scheduledAt: dose.scheduledAt) }
            Button("Pick a time", systemImage: "calendar.badge.clock", action: onPickTime)
        } label: {
            Label("More", systemImage: "ellipsis")
                .frame(minHeight: 44)
        }
        .buttonStyle(.lifeBoardChip)
        .accessibilityLabel("More options for \(medication.name)")
    }

    private func logButton(_ title: String, status: MedicationEventStatus) -> some View {
        Button(title) {
            Task { await store.resolveMedication(medication, event: dose, status: status) }
        }
        .buttonStyle(.lifeBoardChip)
        .controlSize(.small)
        .frame(minHeight: 44)
    }

    private func correct(to status: MedicationEventStatus, scheduledAt: Date) {
        Task {
            await store.correctMedicationEvent(
                dose, status: status, scheduledAt: scheduledAt, resolvedAt: nil, note: dose.note
            )
        }
    }
}
