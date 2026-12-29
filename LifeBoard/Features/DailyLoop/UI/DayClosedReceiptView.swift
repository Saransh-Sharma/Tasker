import SwiftUI

/// The receipt a closed day shows, whether it was closed a moment ago or before
/// the app was last opened.
struct DayClosedReceiptView: View {
    let store: DayCloseStore
    let onUndone: () -> Void
    let onDone: () -> Void

    var body: some View {
        title.font(Typography.body())
        // No receipt to reverse means no Undo, rather than one that does nothing.
        if store.appliedReceipt != nil {
            Button("Undo") {
                Task {
                    await store.undoClose()
                    onUndone()
                }
            }
            .buttonStyle(.lifeBoardChip)
            .accessibilityIdentifier("dayClose.undo")
            // Stated plainly, because the two writes really are separate and
            // pretending otherwise would be the lie.
            Text("Undo puts your tasks back. Your note stays.")
                .font(Typography.metadata())
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        }
        Button("Done") { onDone() }
            .buttonStyle(.lifeBoardPrimary)
    }

    private var title: Text {
        guard let closedAt = store.closedAt else { return Text("Day closed") }
        return Text("Day closed at \(closedAt.formatted(date: .omitted, time: .shortened))")
    }
}
