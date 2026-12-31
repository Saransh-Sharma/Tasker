import SwiftUI

extension PlanDayTimeCanvas {
    func freeWindowLayer(width: CGFloat) -> some View {
        // Labels step below finished focus as they do below a card.
        let cards = drawnCards + pastFocusFrames
        return ForEach(snapshot.freeWindows) { window in
            freeWindowCard(window, width: max(1, width - rulerWidth - 8), cards: cards)
                .offset(x: rulerWidth, y: yPosition(window.startAt))
        }
    }

    /// Drawn whole, so the day keeps its shape and all of it takes a tap; the
    /// sheet offers only what is still ahead.
    private func freeWindowCard(_ window: FreeWindow, width: CGFloat, cards: [ClosedRange<CGFloat>]) -> some View {
        let isOpen = PlanOpenTime.slot(in: window, now: Date()) != nil
        return freeWindowFace(window, width: width, cards: cards)
            .contentShape(Rectangle())
            // A tap gesture, not a button: it says where the tap was, and
            // fingers that pinch across open time do not count as one.
            .onTapGesture { point in openSheet(for: window, atY: point.y) }
            .allowsHitTesting(isOpen)
            .accessibilityHidden(isOpen == false)
            .accessibilityLabel("Free time, \(timeLabel(window.startAt)) to \(timeLabel(window.endAt))")
            .accessibilityHint("Opens block options")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { openSheet(for: window, atY: 0) }
            .accessibilityIdentifier("plan.canvas.freeWindow.\(window.id)")
    }

    private func freeWindowFace(_ window: FreeWindow, width: CGFloat, cards: [ClosedRange<CGFloat>]) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
        let inset = PlanCanvasColumns.labelInset(windowTop: yPosition(window.startAt), cards: cards)
        // Keep the label on its own paper. The open interval can be
        // several screens tall and cross the lake, the drawer and the dock.
        return ZStack(alignment: .topLeading) {
            shape.fill(Color(SemanticColorTokens.foundationSageAccent).opacity(0.12))
            shape.stroke(
                Color(SemanticColorTokens.foundationSageInk).opacity(0.34),
                style: StrokeStyle(lineWidth: 1, dash: [5, 4])
            )
            ViewThatFits(in: .vertical) {
                freeWindowLabel(window)
                    .boundedToScrollPort(requiresWholeLine: true)
                // At high zoom-out or large type a caption may cross the
                // next appointment. The entire slot still reads its range.
                Color.clear.frame(height: 0)
            }
            .padding(.horizontal, 8)
            .padding(.top, inset)
        }
        .frame(width: width, height: windowHeight(window), alignment: .topLeading)
    }

    /// Open time stays quiet: short gaps carry no words at all.
    @ViewBuilder
    private func freeWindowLabel(_ window: FreeWindow) -> some View {
        let remaining = window.upcoming(now: Date(), minimum: 15 * 60)?.duration ?? 0
        let full = PlanCanvasGeometry.labelsOpenWindow(duration: remaining)
        if full || PlanCanvasGeometry.labelsOpenWindowBriefly(duration: remaining) {
            let duration = LifeBoardDuration.text(seconds: remaining)
            Text(full ? String(localized: "Open · \(duration)") : duration)
                .lifeboardFont(full ? .caption1 : .caption2)
                .fontWeight(.semibold)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
                .padding(.vertical, full ? 4 : 0)
                .background(Color.lifeboard(.bgCanvas), in: Capsule())
                .padding(.top, full ? 4 : 0)
        }
    }

    private func openSheet(for window: FreeWindow, atY y: CGFloat) {
        let minutes = Int(max(0, yPosition(window.startAt) + y) / hourHeight * 60)
        let tapped = PlanCanvasGeometry.date(atWallClockMinutes: minutes, after: timelineStart)
        guard let draft = PlanOpenTimeDraft(tapped: tapped, in: window, now: Date()) else { return }
        Haptic.pick.play()
        openTime = draft
    }

    func openTimeSheet(_ draft: PlanOpenTimeDraft) -> some View {
        PlanOpenTimeSheet(draft: draft, tasks: draft.tasks(from: snapshot), onAdd: addBlock)
    }

    /// The block the dragged task would become.
    @ViewBuilder
    func dropGhostLayer(width: CGFloat) -> some View {
        if let landingY {
            let start = dropStart(forY: landingY)
            let duration = drag?.carried?.duration ?? PlanCanvasDrag.unknownDuration
            let height = blockHeight(from: start, to: start.addingTimeInterval(duration))
            PlanCanvasDropGhost(
                title: drag?.carried?.title,
                start: start,
                duration: duration,
                size: CGSize(width: max(1, width - rulerWidth - 8), height: height)
            )
            .offset(x: rulerWidth, y: yPosition(start))
            .animation(InteractionMotion.dragRelease(reduceMotion: reduceMotion), value: start)
        }
    }

    private func timeLabel(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
