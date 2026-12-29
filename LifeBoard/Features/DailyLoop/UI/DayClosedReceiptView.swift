import SwiftUI

/// The receipt a closed day shows, whether it was closed a moment ago or before
/// the app was last opened.
struct DayClosedReceiptView: View {
    let store: DayCloseStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AdaptiveStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.closeReceiptText)
                        .lifeboardFont(.headline)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    if let closedAt = store.closedAt {
                        Text(closedAt.formatted(date: .omitted, time: .shortened))
                            .lifeboardFont(.support)
                            .monospacedDigit()
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    }
                }
                Spacer(minLength: 8)
                // No receipt to reverse means no Undo, rather than one that does nothing.
                if store.appliedReceipt != nil {
                    Button("Undo") {
                        Haptic.decline.play()
                        Task { await store.undoClose() }
                    }
                    .buttonStyle(.lifeBoardChip)
                    // The tasks and the note are two separate saves.
                    .accessibilityHint("Keeps your note")
                    .accessibilityIdentifier("dayClose.undo")
                }
            }
            if case let .recoverableFailure(failure) = store.applyPhase {
                Text(failure.message)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
        }
        .dayCloseCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dayClose.receipt")
    }
}
