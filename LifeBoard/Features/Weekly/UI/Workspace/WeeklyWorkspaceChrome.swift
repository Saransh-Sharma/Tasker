import SwiftUI

// MARK: - Shared values

/// A day's load, as both the ribbon chip and the wide column need it.
struct WeeklyWorkspaceDayMetrics {
    let placedCount: Int
    let plannedMinutes: Int
    let usableMinutes: Int
    let isToday: Bool

    var drawnFraction: Double {
        WeeklyWorkspaceLoad.drawnFraction(plannedMinutes: plannedMinutes, usableMinutes: usableMinutes)
    }
    var isOverCapacity: Bool {
        WeeklyWorkspaceLoad.isOverCapacity(plannedMinutes: plannedMinutes, usableMinutes: usableMinutes)
    }
    var summary: String {
        WeeklyWorkspaceLoad.summary(
            plannedMinutes: plannedMinutes,
            usableMinutes: usableMinutes,
            placedCount: placedCount
        )
    }
    var overloadHint: String? {
        WeeklyWorkspaceLoad.overloadHint(plannedMinutes: plannedMinutes, usableMinutes: usableMinutes)
    }
}

struct WeeklyWorkspaceDayMeeting {
    let commitment: CalendarCommitment
    let intent: WeeklyMeetingIntent
    let occurrenceKey: String
}

// MARK: - Shared chrome

struct WeeklyWorkspaceHairline: View {
    var body: some View {
        Rectangle()
            .fill(Color(SemanticColorTokens.foundationHairline))
            .frame(height: 0.5)
    }
}

struct WeeklyWorkspaceVerticalHairline: View {
    var body: some View {
        Rectangle()
            .fill(Color(SemanticColorTokens.foundationHairline))
            .frame(width: 0.5)
            .frame(maxHeight: .infinity)
    }
}

/// The load bar. Colour carries no information on its own — every state it
/// can be in is also in `metrics.summary`, which is what VoiceOver reads and
/// what survives greyscale.
struct WeeklyWorkspaceLoadBar: View {
    let metrics: WeeklyWorkspaceDayMetrics

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(SemanticColorTokens.metricRingTrack).opacity(0.5))
                Capsule()
                    .fill(
                        metrics.isOverCapacity
                            ? Color(SemanticColorTokens.foundationApricotAccent)
                            : Color(SemanticColorTokens.foundationSageAccent)
                    )
                    .frame(
                        width: min(
                            geometry.size.width,
                            geometry.size.width * metrics.drawnFraction
                        )
                    )
                    // The bar grows to its new load rather than jumping, and an
                    // over-capacity day keeps a slow pulse so it reads as a live
                    // warning instead of a coloured rectangle.
                    .lifeBoardMotion(.localState, value: metrics.drawnFraction)
                    .lifeBoardAmbientBreath(
                        role: .liveIndicator,
                        intensity: metrics.isOverCapacity ? 1 : 0
                    )
            }
        }
        .frame(height: 3)
        .padding(.horizontal, 4)
        .accessibilityHidden(true)
    }
}

/// Drag is never the only way to move something. Every row offers the shared
/// Move sheet, from its menu and as a VoiceOver action.
///
/// A free function rather than a `View`: it is spliced straight into
/// `.contextMenu` and `.accessibilityActions`, both of which read the buttons
/// themselves. `onMove` is nil where the shell has not wired moving.
@MainActor
@ViewBuilder
func weeklyWorkspaceMoveAction(_ ids: Set<UUID>, onMove: ((Set<UUID>) -> Void)?) -> some View {
    if let onMove {
        Button("Move…", systemImage: "arrow.right.circle") { onMove(ids) }
    }
}

// MARK: - Sheets and receipts

struct WeeklyWorkspaceCompletionSheet: View {
    let title: String
    let summary: String
    let completionTrigger: Int
    @Binding var showsCompletion: Bool
    let onFinish: () -> Void
    /// Nil when this sitting changed nothing.
    let onUndo: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .lifeboardFont(.title2)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(Color(SemanticColorTokens.foundationSurfaceSolid))
                    .lifeboardFirstLight(
                        trigger: completionTrigger,
                        tint: Color(SemanticColorTokens.foundationApricotAccent)
                    )
            }

            // Availability branch removed: the deployment target is 26.0.
            GlassEffectContainer(spacing: 12) { completionActions }
            Spacer(minLength: 0)
        }
        .padding(22)
        .background(Color(SemanticColorTokens.foundationCanvas).ignoresSafeArea())
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(300)])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("plan.week.workspace.completion")
    }

    private var completionActions: some View {
        VStack(spacing: 12) {
            Button {
                onFinish()
            } label: {
                Text("Finish")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .lifeBoardSystemGlass(
                .regular,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous),
                interactive: true
            )
            .tint(Color(SemanticColorTokens.foundationApricotInk))
            .accessibilityIdentifier("plan.week.workspace.finish")

            HStack(spacing: 24) {
                if let onUndo {
                    Button("Undo", action: onUndo)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("plan.week.workspace.undoPlan")
                }
                Button("Keep planning") { showsCompletion = false }
                    .frame(minHeight: 44)
            }
            .font(.subheadline.weight(.medium))
            .buttonStyle(.plain)
        }
    }
}

/// The shared receipt bar rather than a hand-rolled toast: one silhouette
/// with the rest of the app, a dismiss control, and copy that stacks at
/// accessibility sizes.
struct WeeklyWorkspaceReceiptToast: View {
    let receipt: WorkspaceReceipt?
    let onUndo: (WeeklyWorkspaceUndoToken) -> Void
    let onDismiss: () -> Void

    var body: some View {
        if let receipt {
            ReceiptBar(
                ActionReceiptPresentation(id: receipt.id, message: receipt.message),
                undo: receipt.undoToken.map { token in { onUndo(token) } },
                destination: nil,
                onDismiss: onDismiss
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityIdentifier("plan.week.workspace.receipt")
        }
    }
}
