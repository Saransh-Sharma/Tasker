import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Logs a tracker where it is listed: "+1", "Yes" and "No", or a stepper.
/// A tracker that needs typing keeps "Log", which opens its form.
struct TrackerRowControls: View {
    let store: TrackStore
    let tracker: TrackerDefinitionValue
    let onOpenForm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            control
            receipt
        }
        .lifeBoardMotion(.contentInsertion, value: isReceiptShown)
    }

    @ViewBuilder private var control: some View {
        switch TrackerDay.control(for: tracker) {
        case .plusOne:
            if TrackerDay.nextCount(for: tracker, in: store.trackerEntries) == nil {
                form
            } else {
                Button("+1") { Task { await store.logPlusOne(tracker) } }
                    .buttonStyle(.lifeBoardChip)
                    .disabled(store.isLoggingInRow)
                    .accessibilityLabel("Add 1 to \(tracker.title)")
                    .accessibilityIdentifier("track.tracker.plusOne.\(tracker.id.uuidString)")
            }
        case .yesNo:
            HStack(spacing: 8) {
                answer(true)
                answer(false)
            }
        case .scale: scale
        case .form: form
        }
    }

    private var form: some View {
        Button("Log") {
            Haptic.pick.play()
            onOpenForm()
        }
        .buttonStyle(.lifeBoardChip)
        .accessibilityLabel("Log \(tracker.title)")
        .accessibilityIdentifier("track.tracker.log.\(tracker.id.uuidString)")
    }

    private var today: TrackerEntryValue? {
        TrackerDay.logs(of: tracker, in: store.trackerEntries).first
    }

    private func answer(_ value: Bool) -> some View {
        let isOn = today.flatMap(TrackerDay.boolean) == value
        return Button { Task { await store.logAnswer(value, for: tracker) } } label: {
            HStack(spacing: 4) {
                if isOn { Image(systemName: "checkmark").accessibilityHidden(true) }
                if value { Text("Yes") } else { Text("No") }
            }
        }
        .buttonStyle(.lifeBoardChip)
        .disabled(store.isLoggingInRow)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
        .accessibilityIdentifier("track.tracker.\(value ? "yes" : "no").\(tracker.id.uuidString)")
    }

    private var scale: some View {
        HStack(spacing: 8) {
            step(-1, symbol: "minus")
            // Blank until something is logged today.
            Text(today.flatMap(TrackerDay.number)?.formatted() ?? " ")
                .lifeboardFont(.headline)
                .monospacedDigit()
                .frame(minWidth: 44)
                .accessibilityHidden(true)
            step(1, symbol: "plus")
        }
        .accessibilityElement(children: .contain)
    }

    private func step(_ change: Double, symbol: String) -> some View {
        let isPossible = TrackerDay.nextRating(for: tracker, in: store.trackerEntries, step: change) != nil
        return Button { Task { await store.stepRating(tracker, by: change) } } label: {
            Image(systemName: symbol).frame(minWidth: 24)
        }
        .buttonStyle(.lifeBoardChip)
        .disabled(isPossible == false || store.isLoggingInRow)
        .accessibilityLabel(change > 0 ? "Raise \(tracker.title)" : "Lower \(tracker.title)")
        .accessibilityValue(store.trackerFact(tracker) ?? String(localized: "Not logged"))
        .accessibilityIdentifier("track.tracker.\(change > 0 ? "raise" : "lower").\(tracker.id.uuidString)")
    }

    private var isReceiptShown: Bool { store.trackerRowReceipt?.trackerID == tracker.id }

    @ViewBuilder private var receipt: some View {
        if let receipt = store.trackerRowReceipt, receipt.trackerID == tracker.id {
            ReceiptBar(
                ActionReceiptPresentation(id: receipt.id, message: String(localized: "\(tracker.title) logged")),
                undo: { Task { await store.undoRowLog(receipt) } },
                onDismiss: { store.trackerRowReceipt = nil }
            )
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityIdentifier("track.tracker.receipt")
        }
    }
}
