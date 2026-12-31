import CoreGraphics
import SwiftUI

/// The side of a row an action is revealed from, in reading order.
public enum SwipeRowEdge: Hashable, Sendable {
    case leading
    case trailing
}

/// What a sideways drag on a row currently means.
public enum SwipeRowOutcome: Hashable, Sendable {
    /// Not a row swipe: vertical, too short, from the system edge, or toward a
    /// side with no action.
    case none
    /// Following the finger, but short of the commit distance.
    case revealing(SwipeRowEdge)
    case armedLeading
    case armedTrailing(Int)
    case commitLeading
    case commitTrailing(Int)
}

/// The decision behind `SwipeActionRow`, free of view state so it can be tested.
///
/// `translation` and the start position are physical (positive is rightward), as
/// `DragGesture` reports them; mirroring for right-to-left happens here.
public struct SwipeRowResolver: Equatable, Sendable {
    /// Travel before the direction of a drag is judged.
    public static let minimumTravel: CGFloat = 12
    /// How much wider than tall a drag must be to count as sideways.
    public static let horizontalDominance: CGFloat = 2
    /// Share of the row width that commits the first action.
    public static let commitFraction: CGFloat = 0.3
    /// The strip the system back-swipe owns.
    public static let systemEdgeWidth: CGFloat = 20
    public static let maximumTrailingActions = 2

    public let rowWidth: CGFloat
    /// Right edge of the container in global coordinates. The back-swipe starts
    /// there in right-to-left layouts, so it is only read for those.
    public let containerMaxX: CGFloat?
    public let layoutDirection: LayoutDirection
    public let hasLeading: Bool
    public let trailingCount: Int

    public init(
        rowWidth: CGFloat,
        containerMaxX: CGFloat? = nil,
        layoutDirection: LayoutDirection = .leftToRight,
        hasLeading: Bool,
        trailingCount: Int
    ) {
        self.rowWidth = rowWidth
        self.containerMaxX = containerMaxX
        self.layoutDirection = layoutDirection
        self.hasLeading = hasLeading
        self.trailingCount = min(max(trailingCount, 0), Self.maximumTrailingActions)
    }

    /// Whether this drag belongs to the row rather than to the scroll view or
    /// the navigation stack.
    public func engages(translation: CGSize, startX: CGFloat) -> Bool {
        let horizontal = abs(translation.width)
        return rowWidth > 0
            && horizontal >= Self.minimumTravel
            && horizontal >= abs(translation.height) * Self.horizontalDominance
            && startsAtSystemEdge(startX) == false
            && edge(forOffset: translation.width) != nil
    }

    public func outcome(
        translation: CGSize,
        startX: CGFloat,
        isReleased: Bool
    ) -> SwipeRowOutcome {
        guard engages(translation: translation, startX: startX),
              let edge = edge(forOffset: translation.width) else { return .none }
        let fraction = abs(translation.width) / rowWidth
        guard fraction >= Self.commitFraction else { return .revealing(edge) }
        switch edge {
        case .leading:
            return isReleased ? .commitLeading : .armedLeading
        case .trailing:
            // A second action sits one more commit distance along.
            let index = min(trailingCount - 1, fraction >= Self.commitFraction * 2 ? 1 : 0)
            return isReleased ? .commitTrailing(index) : .armedTrailing(index)
        }
    }

    /// The side a physical offset reveals, or `nil` when it has no action.
    public func edge(forOffset offset: CGFloat) -> SwipeRowEdge? {
        guard offset != 0 else { return nil }
        let towardTrailing = layoutDirection == .rightToLeft ? offset < 0 : offset > 0
        if towardTrailing { return hasLeading ? .leading : nil }
        return trailingCount > 0 ? .trailing : nil
    }

    /// Follows the finger up to the last commit distance, then resists.
    public func contentOffset(for translation: CGFloat) -> CGFloat {
        guard let edge = edge(forOffset: translation) else { return 0 }
        let steps: CGFloat = edge == .trailing ? CGFloat(trailingCount) : 1
        return RubberBand.offset(translation, limit: rowWidth * Self.commitFraction * steps)
    }

    private func startsAtSystemEdge(_ startX: CGFloat) -> Bool {
        guard layoutDirection == .rightToLeft else { return startX < Self.systemEdgeWidth }
        guard let containerMaxX else { return false }
        return startX > containerMaxX - Self.systemEdgeWidth
    }
}
