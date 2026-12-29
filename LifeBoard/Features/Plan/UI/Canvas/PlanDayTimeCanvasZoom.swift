import SwiftUI

/// Where a pinch, or a zoom from the menu, started. Every frame is worked out
/// from here, so the time under the fingers does not creep.
struct PlanCanvasZoomStart: Equatable {
    let hourHeight: CGFloat
    let scrollOffset: CGFloat
    let viewportY: CGFloat
}

/// The scroll view's latest geometry. A reference the canvas does not observe:
/// kept as state, every point scrolled would redraw the day.
@MainActor
final class PlanCanvasViewport {
    var offset: CGFloat = 0
    var height: CGFloat = 0
    var lastPinchAt: Date = .distantPast

    /// Two fingers coming off the glass also end a drag, which is not a day swipe.
    func justPinched(now: Date = Date()) -> Bool { now.timeIntervalSince(lastPinchAt) < 0.4 }
}

private struct PlanCanvasScrollReading: Equatable {
    let offset: CGFloat
    let height: CGFloat
}

extension PlanDayTimeCanvas {
    var hourHeight: CGFloat {
        liveHourHeight ?? PlanCanvasScale.nearest(to: CGFloat(storedHourHeight))
    }

    /// Everything zooming asks of the scroll view.
    func zoomable(_ canvas: some View) -> some View {
        canvas
            .scrollPosition($scrollPosition)
            .scrollDisabled(isPinching)
            .onScrollGeometryChange(for: PlanCanvasScrollReading.self) { geometry in
                PlanCanvasScrollReading(
                    offset: geometry.contentOffset.y + geometry.contentInsets.top,
                    height: geometry.containerSize.height
                )
            } action: { _, reading in
                viewport.offset = reading.offset
                viewport.height = reading.height
            }
            .simultaneousGesture(pinch)
            // Also runs when the system takes the touches away, which `onEnded`
            // does not hear about.
            .onChange(of: isPinching) { _, active in
                if active == false { settlePinch() }
            }
            .onChange(of: storedHourHeight) { _, height in zoom(to: CGFloat(height)) }
            .onAppear { if liveHourHeight == nil { liveHourHeight = hourHeight } }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .updating($isPinching) { _, state, _ in state = true }
            .onChanged { value in
                guard landingY == nil else { return }
                let start = zoomStart ?? PlanCanvasZoomStart(
                    hourHeight: hourHeight,
                    scrollOffset: viewport.offset,
                    viewportY: value.startLocation.y
                )
                zoomStart = start
                let next = PlanCanvasScale.height(from: start.hourHeight, magnification: value.magnification)
                if PlanCanvasScale.nearest(to: next) != PlanCanvasScale.nearest(to: hourHeight) { Haptic.pick.play() }
                draw(next, from: start)
            }
    }

    private func settlePinch() {
        viewport.lastPinchAt = Date()
        guard let start = zoomStart else { return }
        zoomStart = nil
        settle(on: PlanCanvasScale.nearest(to: hourHeight), from: start)
    }

    /// "Zoom in" and "Zoom out" change the stored height; the middle of the
    /// screen stays where it is.
    private func zoom(to height: CGFloat) {
        let target = PlanCanvasScale.nearest(to: height)
        guard zoomStart == nil, target != liveHourHeight else { return }
        settle(on: target, from: PlanCanvasZoomStart(
            hourHeight: hourHeight,
            scrollOffset: viewport.offset,
            viewportY: viewport.height / 2
        ))
    }

    private func settle(on height: CGFloat, from start: PlanCanvasZoomStart) {
        withAnimation(InteractionMotion.dragRelease(reduceMotion: reduceMotion)) {
            draw(height, from: start)
        }
        storedHourHeight = Double(height)
    }

    private func draw(_ height: CGFloat, from start: PlanCanvasZoomStart) {
        liveHourHeight = height
        scrollPosition.scrollTo(y: PlanCanvasScale.scrollOffset(
            keeping: start.viewportY,
            from: start.scrollOffset,
            oldHeight: start.hourHeight,
            newHeight: height,
            hours: hourSpan,
            viewportHeight: viewport.height
        ))
    }

    /// The ruler, as one adjustable control.
    var zoomControl: some View {
        Color.clear
            .frame(width: rulerWidth, height: 44)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Timeline zoom")
            .accessibilityValue("\(PlanCanvasScale.position(of: hourHeight)) of \(PlanCanvasScale.steps.count)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(to: PlanCanvasScale.zoomedIn(from: hourHeight))
                case .decrement: step(to: PlanCanvasScale.zoomedOut(from: hourHeight))
                @unknown default: break
                }
            }
            .accessibilityIdentifier("plan.canvas.zoom")
    }

    private func step(to height: CGFloat?) {
        guard let height else { return }
        Haptic.pick.play()
        storedHourHeight = Double(height)
    }
}

/// "Zoom in" and "Zoom out", for Plan's "…" menu. The canvas follows the stored
/// height, so these need nothing passed to them.
struct PlanCanvasZoomButtons: View {
    @AppStorage(PlanCanvasScale.defaultsName) private var storedHourHeight = Double(PlanCanvasScale.standard)

    var body: some View {
        button("Zoom in", "plus", to: PlanCanvasScale.zoomedIn(from: height))
            .accessibilityIdentifier("plan.canvas.zoomIn")
        button("Zoom out", "minus", to: PlanCanvasScale.zoomedOut(from: height))
            .accessibilityIdentifier("plan.canvas.zoomOut")
    }

    private var height: CGFloat { CGFloat(storedHourHeight) }

    private func button(_ title: LocalizedStringKey, _ symbol: String, to target: CGFloat?) -> some View {
        Button(title, systemImage: symbol) {
            guard let target else { return }
            Haptic.pick.play()
            storedHourHeight = Double(target)
        }
        .disabled(target == nil)
    }
}
