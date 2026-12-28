import SwiftUI

struct EvaDayTaskActionsView: View {
    let actions: [EvaDayTaskAction]
    let isProcessing: Bool
    let actionTitle: (EvaDayTaskAction) -> String
    let actionHandler: (EvaDayTaskAction) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            ForEach(actions, id: \.rawValue) { action in
                EvaDayTaskActionButtonView(
                    action: action,
                    title: actionTitle(action),
                    isProcessing: isProcessing,
                    actionHandler: actionHandler
                )
            }
        }
    }
}

private struct EvaDayTaskActionButtonView: View {
    let action: EvaDayTaskAction
    let title: String
    let isProcessing: Bool
    let actionHandler: (EvaDayTaskAction) -> Void

    var body: some View {
        if action == .done {
            Button(title) {
                actionHandler(action)
            }
            .buttonStyle(.lifeBoardPrimaryCompact)
            .tint(Color.lifeboard(.accentPrimary))
            .disabled(isProcessing)
        } else {
            Button(title) {
                actionHandler(action)
            }
            .buttonStyle(.lifeBoardChip)
            .tint(Color.lifeboard(.accentMuted))
            .disabled(isProcessing)
        }
    }
}
