import CoreGraphics
import Foundation

/// How tall an hour is drawn on the day canvas: four steps, reached by a pinch
/// or by "Zoom in" and "Zoom out". Pure, so the rules are tested without
/// rendering.
enum PlanCanvasScale {
    static let steps: [CGFloat] = [44, 66, 96, 132]
    static let standard: CGFloat = 66
    static let defaultsName = "plan.canvas.hourHeight.v1"

    /// Room above the first hour for its label, centered on its line, and below
    /// the last one.
    static let topInset: CGFloat = 12
    static let bottomInset: CGFloat = 24

    /// The step a height settles on. Halfway goes to the taller one.
    static func nearest(to height: CGFloat) -> CGFloat {
        guard height.isFinite else { return standard }
        return steps.reversed().min { abs($0 - height) < abs($1 - height) } ?? standard
    }

    /// The height under a pinch: it follows the fingers and stops at the first
    /// and last step.
    static func height(from start: CGFloat, magnification: CGFloat) -> CGFloat {
        let proposed = start * magnification
        guard proposed.isFinite else { return start }
        return min(max(proposed, steps.first ?? standard), steps.last ?? standard)
    }

    /// The next taller step, or `nil` at the tallest.
    static func zoomedIn(from height: CGFloat) -> CGFloat? {
        let current = nearest(to: height)
        return steps.first { $0 > current }
    }

    /// The next shorter step, or `nil` at the shortest.
    static func zoomedOut(from height: CGFloat) -> CGFloat? {
        let current = nearest(to: height)
        return steps.last { $0 < current }
    }

    /// 1 to 4, for VoiceOver.
    static func position(of height: CGFloat) -> Int {
        (steps.firstIndex(of: nearest(to: height)) ?? 0) + 1
    }

    /// Where to scroll so the time at `viewportY` stays there when the hour
    /// height changes. Stops at the ends of the day.
    static func scrollOffset(
        keeping viewportY: CGFloat,
        from start: CGFloat,
        oldHeight: CGFloat,
        newHeight: CGFloat,
        hours: Int,
        viewportHeight: CGFloat
    ) -> CGFloat {
        guard oldHeight > 0 else { return start }
        let hoursFromTop = (start + viewportY - topInset) / oldHeight
        let wanted = hoursFromTop * newHeight + topInset - viewportY
        let content = topInset + CGFloat(hours) * newHeight + 1 + bottomInset
        return min(max(0, wanted), max(0, content - viewportHeight))
    }
}
