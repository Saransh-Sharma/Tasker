import LifeBoardUI
import SwiftUI

/// A turn that got no answer, shown above the composer instead of being
/// written into the thread. One label, one action; sending again clears it.
struct ChatGenerationFailureRow: View {
    let copy: EvaFailureCopy
    let onAction: (EvaFailureCopy.Action) -> Void

    init(failure: ChatGenerationFailure, canUseOffline: Bool, onAction: @escaping (EvaFailureCopy.Action) -> Void) {
        copy = .row(for: failure.kind, message: failure.message, canRunHere: canUseOffline)
        self.onAction = onAction
    }

    var body: some View {
        AdaptiveStack(spacing: Theme.Spacing.sm) {
            Text(copy.label)
                .lifeboardFont(.bodyStrong)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(copy.action.title) { onAction(copy.action) }
                .buttonStyle(.lifeBoardChip)
                .accessibilityIdentifier("chat.generationFailure.action")
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardWidgetGlass(cornerRadius: Radius.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.generationFailure")
    }
}
