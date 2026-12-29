import SwiftUI
import UIKit

/// A calendar event, fixed block or timed task drawn on the day canvas. A card
/// that stands for a task opens it; the others are read-only.
///
/// Conflict detection and vertical sizing stay with the canvas, which is the
/// only thing that can see the whole day; this receives the answers.
struct PlanCanvasCommitmentCard: View {
    let commitment: PlanningFixedCommitment
    let width: CGFloat
    let height: CGFloat
    let conflict: Bool
    var onOpenTask: (UUID) -> Void = { _ in }

    var body: some View {
        if let taskID = commitment.taskID {
            Button { onOpenTask(taskID) } label: {
                card.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityHint("Opens the task")
            .accessibilityIdentifier("plan.canvas.task.\(taskID.uuidString)")
        } else {
            card
        }
    }

    private var card: some View {
        // Same reasoning as the block card: once lanes split the canvas the
        // icons eat the title, and the tint already says "conflict".
        let compact = width < 140
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                if compact == false {
                    Image(systemName: commitment.symbolName)
                }
                Text(commitment.title).lineLimit(1)
                if conflict, compact == false { Image(systemName: "exclamationmark.triangle.fill") }
            }
            .font(.caption.weight(.semibold))
            Text(
                compact
                    ? PlanSectionCopy.time(commitment.startAt)
                    : commitment.timeLine
            )
            .font(.caption2).lineLimit(1)
        }
        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
        .padding(.horizontal, compact ? 5 : 9)
        .frame(
            width: max(1, width),
            height: height,
            alignment: .topLeading
        )
        // The tint lies on the card, not in place of it: over the night lake a
        // 20% wash left dark ink on dark water.
        .background(
            Color(SemanticColorTokens.foundationApricotAccent).opacity(conflict ? 0.20 : 0),
            in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
        )
        .background(
            Color(SemanticColorTokens.foundationSurfaceRecessed),
            in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
        )
        .overlay { RoundedRectangle(cornerRadius: Radius.field, style: .continuous).stroke(Color(SemanticColorTokens.foundationHairline), lineWidth: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(commitment.title), \(PlanSectionCopy.time(commitment.startAt)) to \(PlanSectionCopy.time(commitment.endAt))\(conflict ? ", overlaps another event" : "")")
    }
}
