import SwiftUI

/// Several tasks from one text, to check before they are added together.
struct CaptureBatchSheet: View {
    let review: CaptureBatchReview
    let onAdd: @MainActor ([CaptureBatchEntry]) async -> Bool

    @State private var phase: LifeBoardComposerPhase = .idle
    @Environment(\.dismiss) private var dismiss

    private var isSaving: Bool {
        if case .running = phase { return true }
        return false
    }

    var body: some View {
        let count = review.entries.count
        ComposerScaffold(
            title: String(localized: "Review tasks"),
            titleDisplayMode: .inline,
            identifier: "capture.batch",
            isDismissBlocked: isSaving,
            cancelIdentifier: "capture.batch.cancel"
        ) {
            ForEach(review.rows) { row in
                CaptureBatchRowView(row: row) { review.remove(row) }
                    .disabled(isSaving)
            }
        } commit: {
            ComposerCommitBar(
                title: String(localized: "Add \(count)"),
                runningTitle: String(localized: "Adding…"),
                successTitle: String(localized: "Added"),
                phase: phase,
                isEnabled: count > 0 && isSaving == false,
                identifier: "capture.batch.add",
                action: add
            )
        }
        .lifeBoardMotion(.cardReflow, value: review.rows.count)
    }

    private func add() {
        guard isSaving == false else { return }
        let entries = review.entries
        guard entries.isEmpty == false else { return }
        phase = .running(progress: nil)
        Task {
            if await onAdd(entries) {
                dismiss()
            } else {
                Haptic.fail.play()
                phase = .recoverableFailure(.init(
                    message: String(localized: "Couldn’t add tasks. Try again."),
                    recovery: .retry
                ))
            }
        }
    }
}

private struct CaptureBatchRowView: View {
    let row: CaptureBatchRow
    let onRemove: () -> Void
    @State private var picker = ComposerPickerFocus()

    var body: some View {
        ComposerSection {
            HStack(alignment: .top, spacing: 8) {
                TextField("Task", text: Binding(get: { row.text }, set: { row.text = $0 }), axis: .vertical)
                    .lifeboardFont(.body)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("capture.batch.row.text")
                Button {
                    Haptic.pick.play()
                    onRemove()
                } label: {
                    Image(systemName: "xmark")
                        .lifeboardFont(.caption2)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(row.text)")
                .accessibilityIdentifier("capture.batch.row.remove")
            }
            if let interpretation = row.composer.interpretation, hasChips(interpretation) {
                ComposerInterpretationChips(
                    interpretation: interpretation,
                    edits: row.composer.captureEdits,
                    picker: $picker,
                    onClear: { row.composer.clear($0) }
                )
                ComposerOpenPicker(
                    interpretation: interpretation,
                    edits: row.composer.captureEdits,
                    picker: $picker,
                    onPick: { row.composer.choose($0) }
                )
            }
        }
    }

    private func hasChips(_ interpretation: ComposerInterpretation) -> Bool {
        ComposerChipItem.items(for: interpretation, edits: row.composer.captureEdits).isEmpty == false
    }
}
