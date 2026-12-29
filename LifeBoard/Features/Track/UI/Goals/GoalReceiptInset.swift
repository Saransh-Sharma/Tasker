import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// The Goals screen's receipts: a changed status, else entered progress.
struct GoalReceiptInset: View {
    let store: TrackFoundationStore
    @Binding var transition: GoalTransitionReceipt?
    @Environment(\.lifeBoardShellBottomClearance) private var shellBottomClearance

    var body: some View {
        if let receipt = transition {
            ReceiptBar(
                ActionReceiptPresentation(
                    id: receipt.id,
                    message: ReceiptCopy.goalTransition(receipt.after.effectiveStatus, title: receipt.after.title)
                ),
                undo: { Task { await store.undoGoalTransition(receipt) } },
                onDismiss: { transition = nil }
            )
            .id(receipt.id)
            .padding(.horizontal, 16)
            .padding(.bottom, shellBottomClearance + 8)
            .accessibilityIdentifier("goals.receipt")
        } else {
            UndoReceiptInset(receipts: .track, identifier: "goals.progress.receipt")
        }
    }
}
