import SwiftUI

/// The proposed blocks, drawn over the day at the times they would take.
///
/// The canvas owns how a minute becomes a point and hands that in, so a ghost
/// lands where the real block will.
struct PlanProposalGhostLayer: View {
    let width: CGFloat
    let rulerWidth: CGFloat
    /// The spans already drawn. A ghost over one leaves its title in view.
    let cards: [ClosedRange<CGFloat>]
    let yPosition: @MainActor (Date) -> CGFloat
    let blockHeight: @MainActor (Date, Date) -> CGFloat
    @Environment(\.planProposalPreview) private var preview

    private static let spacing: CGFloat = 4

    var body: some View {
        if let preview {
            let placements = PlanCanvasColumns.placements(for: preview.ghosts.map(Self.item))
            ForEach(preview.ghosts) { ghost in
                let placement = placements[ghost.id.uuidString]
                let place = rect(of: ghost, lane: placement?.lane ?? 0, laneCount: placement?.laneCount ?? 1)
                PlanProposalGhostCard(ghost: ghost, isSettling: preview.isSettling, size: place.size)
                    .offset(x: place.minX, y: place.minY)
                    .transition(.opacity)
            }
        }
    }

    private static func item(_ ghost: ProposalDayPreview.Ghost) -> PlanCanvasColumns.Item {
        PlanCanvasColumns.Item(
            id: ghost.id.uuidString, title: ghost.title, start: ghost.interval.start, end: ghost.interval.end
        )
    }

    private func rect(of ghost: ProposalDayPreview.Ghost, lane: Int, laneCount: Int) -> CGRect {
        let top = yPosition(ghost.interval.start)
        let height = blockHeight(ghost.interval.start, ghost.interval.end)
        // The canvas's own card width.
        let full = max(1, width - rulerWidth - 18)
        let isOverCard = cards.contains { $0.lowerBound < top + height && $0.upperBound > top }
        let available = isOverCard ? full * 0.6 : full
        let lanes = CGFloat(max(1, laneCount))
        let laneWidth = max(1, (available - Self.spacing * (lanes - 1)) / lanes)
        let x = rulerWidth + 6 + (full - available) + CGFloat(lane) * (laneWidth + Self.spacing)
        return CGRect(x: x, y: top, width: laneWidth, height: height)
    }
}

/// A block that is not there yet: a dashed outline, the title, and where it
/// comes from. The outline turns solid once it is saved.
private struct PlanProposalGhostCard: View {
    let ghost: ProposalDayPreview.Ghost
    let isSettling: Bool
    let size: CGSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(ghost.title)
                .lifeboardFont(.caption1)
                .fontWeight(.semibold)
            if size.height >= 40 {
                Text(ProposalPreviewCopy.fact(ghost)).lifeboardFont(.caption2)
            }
        }
        .lineLimit(1)
        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Color(SemanticColorTokens.foundationSurfaceSelected), in: shape)
        .clipShape(shape)
        .overlay { outline }
        .lifeBoardMotion(.localState, value: isSettling)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ProposalPreviewCopy.spoken(ghost))
        .accessibilityIdentifier("plan.proposal.ghost.\(ghost.id.uuidString)")
    }

    /// Only the outline breathes, never the words; with Reduce Motion it is
    /// still.
    private var outline: some View {
        shape
            .stroke(
                Color(SemanticColorTokens.foundationApricotInk),
                style: StrokeStyle(lineWidth: 1.5, dash: isSettling ? [] : [6, 4])
            )
            .lifeBoardAmbientBreath(role: .liveIndicator, intensity: isSettling ? 0 : 1)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.field, style: .continuous) }
}

/// Fades what the proposal would move away, where it still is.
private struct PlanProposalOrigin: ViewModifier {
    let id: String
    @Environment(\.planProposalPreview) private var preview

    func body(content: Content) -> some View {
        let isLeaving = preview?.originIDs.contains(id) ?? false
        content
            .opacity(isLeaving ? 0.4 : 1)
            .lifeBoardMotion(.localState, value: isLeaving)
    }
}

extension View {
    /// `id` is the canvas's own: a block's UUID string, or a commitment's id.
    func planProposalOrigin(id: String) -> some View {
        modifier(PlanProposalOrigin(id: id))
    }
}

/// The same proposal as rows, for the agenda, VoiceOver and the largest text.
struct PlanProposalAgendaRows: View {
    let preview: ProposalDayPreview

    var body: some View {
        if preview.ghosts.isEmpty == false || preview.anytime.isEmpty == false {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(preview.ghosts) { ghost in
                    row(ghost.title, detail: "\(ProposalPreviewCopy.hours(ghost)) · \(ProposalPreviewCopy.fact(ghost))")
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(ProposalPreviewCopy.spoken(ghost))
                        .accessibilityIdentifier("plan.proposal.ghost.\(ghost.id.uuidString)")
                }
                ForEach(Array(preview.anytime.enumerated()), id: \.offset) { _, title in
                    row(title, detail: String(localized: "Anytime"))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Proposed: \(title), anytime")
                }
            }
        }
    }

    private func row(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .lifeboardFont(.bodyStrong)
                .foregroundStyle(Color.lifeboard(.textPrimary))
            Text(detail)
                .lifeboardFont(.caption1)
                .monospacedDigit()
                .foregroundStyle(Color.lifeboard(.textSecondary))
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous).stroke(
                Color(SemanticColorTokens.foundationApricotInk),
                style: StrokeStyle(lineWidth: 1.5, dash: preview.isSettling ? [] : [6, 4])
            )
        }
    }
}
