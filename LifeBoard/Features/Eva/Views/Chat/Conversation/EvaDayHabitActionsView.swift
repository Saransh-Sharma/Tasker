import SwiftUI

struct EvaDayHabitActionsView: View {
    let actions: [EvaDayHabitAction]
    let isProcessing: Bool
    let actionTitle: (EvaDayHabitAction) -> String
    let actionHandler: (EvaDayHabitAction) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            ForEach(actions, id: \.rawValue) { action in
                EvaDayHabitActionButtonView(
                    action: action,
                    title: actionTitle(action),
                    isProcessing: isProcessing,
                    actionHandler: actionHandler
                )
            }
        }
    }
}

private struct EvaDayHabitActionButtonView: View {
    let action: EvaDayHabitAction
    let title: String
    let isProcessing: Bool
    let actionHandler: (EvaDayHabitAction) -> Void

    var body: some View {
        if action == .done || action == .stayedClean {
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
