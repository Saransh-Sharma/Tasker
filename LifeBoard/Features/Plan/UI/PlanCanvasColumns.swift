import CoreGraphics
import Foundation

/// Where overlapping items sit side by side on the day canvas, and which ones
/// overlap. Pure, so the layout is tested without drawing it.
enum PlanCanvasColumns {
    struct Item: Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
    }

    struct Frame: Equatable {
        let x: CGFloat
        let width: CGFloat
    }

    /// Two items that share time, earlier one first.
    struct Overlap: Equatable, Identifiable {
        let first: Item
        let second: Item

        var id: String { "\(first.id)|\(second.id)" }
        /// When both are under way.
        var start: Date { max(first.start, second.start) }
        var names: String { "\(first.title) · \(second.title)" }
    }

    /// `shortestDrawn` is the time the shortest card covers on screen. A
    /// ten-minute block is drawn taller than ten minutes, so without it the
    /// next block was drawn over its lower half.
    static func placements(
        for items: [Item],
        shortestDrawn: TimeInterval = 0
    ) -> [String: PlanTimelineLaneResolver.Placement] {
        PlanTimelineLaneResolver.placements(for: items.map { item in
            PlanTimelineLaneResolver.Item(
                id: item.id,
                start: item.start,
                end: max(item.end, item.start.addingTimeInterval(shortestDrawn))
            )
        })
    }

    static func frame(
        lane: Int,
        laneCount: Int,
        availableWidth: CGFloat,
        spacing: CGFloat
    ) -> Frame {
        let width = PlanTimelineLaneResolver.laneMetrics(
            laneCount: laneCount,
            availableWidth: availableWidth,
            spacing: spacing
        ).laneWidth
        return Frame(x: CGFloat(lane) * (width + spacing), width: width)
    }

    static func overlaps(in items: [Item]) -> [Overlap] {
        let sorted = items.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        var pairs: [Overlap] = []
        for (index, first) in sorted.enumerated() {
            for second in sorted[(index + 1)...] where second.start < first.end && second.end > first.start {
                pairs.append(Overlap(first: first, second: second))
            }
        }
        return pairs
    }

    /// How far down an open window's label starts, so a card that is drawn past
    /// its own end does not cover it.
    static func labelInset(windowTop: CGFloat, cards: [ClosedRange<CGFloat>]) -> CGFloat {
        cards
            .filter { $0.lowerBound <= windowTop && $0.upperBound > windowTop }
            .map { $0.upperBound - windowTop }
            .max() ?? 0
    }
}
