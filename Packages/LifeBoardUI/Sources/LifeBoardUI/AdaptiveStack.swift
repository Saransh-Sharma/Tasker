import LifeBoardTokens
import SwiftUI

/// Side by side when there is room; one under another when there is not.
///
/// Children stack, leading-aligned and offered the full width, at accessibility
/// text sizes or when their natural widths do not fit. A `Layout` rather than
/// `ViewThatFits`, which builds the children once per candidate and loses their
/// state when it switches.
public struct AdaptiveStack<Content: View>: View {
    private let alignment: VerticalAlignment
    private let spacing: CGFloat
    private let stackedSpacing: CGFloat
    private let content: Content

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        alignment: VerticalAlignment = .center,
        spacing: CGFloat = 12,
        stackedSpacing: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.stackedSpacing = stackedSpacing ?? spacing
        self.content = content()
    }

    public var body: some View {
        AdaptiveStackLayout(
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
            horizontal: AnyLayout(HStackLayout(alignment: alignment, spacing: spacing)),
            vertical: AnyLayout(VStackLayout(alignment: .leading, spacing: stackedSpacing))
        ) {
            content
        }
    }
}

/// The choice behind `AdaptiveStack`.
public enum AdaptiveStackAxis: Equatable, Sendable {
    case horizontal
    case vertical

    /// - Parameter availableWidth: `nil` or infinite when the parent is asking
    ///   for the natural size, which is the horizontal one.
    public static func resolve(
        isAccessibilitySize: Bool,
        idealWidth: CGFloat,
        availableWidth: CGFloat?
    ) -> AdaptiveStackAxis {
        if isAccessibilitySize { return .vertical }
        guard let availableWidth, availableWidth.isFinite else { return .horizontal }
        // Half a point absorbs pixel rounding, so a row given exactly its own
        // width does not flip.
        return idealWidth <= availableWidth + 0.5 ? .horizontal : .vertical
    }
}

private struct AdaptiveStackLayout: Layout {
    struct Cache {
        var horizontal: AnyLayout.Cache
        var vertical: AnyLayout.Cache
    }

    let isAccessibilitySize: Bool
    // The stack layouts' own methods are not public; `AnyLayout` exposes them.
    let horizontal: AnyLayout
    let vertical: AnyLayout

    /// Without an orientation a `Spacer` grows along both axes.
    static var layoutProperties: LayoutProperties {
        var properties = LayoutProperties()
        properties.stackOrientation = .horizontal
        return properties
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(
            horizontal: horizontal.makeCache(subviews: subviews),
            vertical: vertical.makeCache(subviews: subviews)
        )
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        switch axis(for: proposal, subviews: subviews, cache: &cache) {
        case .horizontal:
            return horizontal.sizeThatFits(
                proposal: proposal,
                subviews: subviews,
                cache: &cache.horizontal
            )
        case .vertical:
            var size = vertical.sizeThatFits(
                proposal: proposal,
                subviews: subviews,
                cache: &cache.vertical
            )
            if let width = proposal.width, width.isFinite { size.width = max(size.width, width) }
            return size
        }
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) {
        // Judged from the proposal, as the size was, so the two never disagree.
        switch axis(for: proposal, subviews: subviews, cache: &cache) {
        case .horizontal:
            horizontal.placeSubviews(
                in: bounds,
                proposal: proposal,
                subviews: subviews,
                cache: &cache.horizontal
            )
        case .vertical:
            vertical.placeSubviews(
                in: bounds,
                proposal: proposal,
                subviews: subviews,
                cache: &cache.vertical
            )
        }
    }

    private func axis(
        for proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) -> AdaptiveStackAxis {
        let ideal = horizontal.sizeThatFits(
            proposal: .unspecified,
            subviews: subviews,
            cache: &cache.horizontal
        )
        return .resolve(
            isAccessibilitySize: isAccessibilitySize,
            idealWidth: ideal.width,
            availableWidth: proposal.width
        )
    }
}

#Preview("Adaptive stack") {
    VStack(alignment: .leading, spacing: 24) {
        AdaptiveStack {
            Text("Deadline")
            Spacer(minLength: 8)
            Text("Tomorrow 3:00 PM")
        }
        AdaptiveStack {
            Text("Deadline")
            Text("Tomorrow 3:00 PM")
        }
        .frame(width: 160)
    }
    .lifeboardFont(.body)
    .padding(16)
}
