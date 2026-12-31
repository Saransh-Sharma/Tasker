import LifeBoardDomain
import LifeBoardUI
import SwiftUI

/// Home's sections that fold to a counted row. Folding is remembered on this
/// device; nothing is removed.
enum HomeFold: String, CaseIterable {
    case suggestions
    case keepSteady

    var storageKey: String { "home.fold.\(rawValue).v1" }

    /// Open until someone closes it, so nothing goes missing on a first visit.
    static let isExpandedByDefault = true

    func state(in defaults: UserDefaults = .standard) -> CountedDisclosureState {
        CountedDisclosureState(key: storageKey, isExpandedByDefault: Self.isExpandedByDefault, defaults: defaults)
    }
}

/// Keep steady's modules: a card for one with something in it, a row for one
/// that would only say there is nothing.
struct HomeModuleSplit: Equatable {
    var cards: [DashboardWidgetPlacementValue] = []
    var rows: [DashboardWidgetPlacementValue] = []

    static func make(
        _ placements: [DashboardWidgetPlacementValue],
        in plan: HomeDashboardRenderPlan,
        display: (DashboardWidgetPlacementValue, DashboardWidgetKind, WidgetSizePreset) -> HomeTileDisplay
    ) -> HomeModuleSplit {
        var result = HomeModuleSplit()
        for placement in placements {
            guard let kind = plan.resolvedKinds[placement.id],
                  let preset = plan.effectivePresets[placement.id],
                  display(placement, kind, preset) != .content
            else {
                result.cards.append(placement)
                continue
            }
            result.rows.append(placement)
        }
        return result
    }
}

/// A counted section on one surface: the count, then what it holds in place.
struct HomeFoldSection<Content: View>: View {
    let fold: HomeFold
    let title: String
    let count: Int
    var detail: String?
    let palette: DaypartPalette
    @ViewBuilder let content: () -> Content

    var body: some View {
        CountedDisclosureRow(
            title: title,
            count: count,
            detail: detail,
            storageKey: fold.storageKey,
            isExpandedByDefault: HomeFold.isExpandedByDefault,
            content: content
        )
        .boundedToScrollPort()
        .padding(.horizontal, HomeFoldMetrics.inset)
        .padding(.vertical, 12)
        .lifeBoardWidgetGlass(cornerRadius: Radius.card, palette: palette, homeTile: true)
        .accessibilityElement(children: .contain)
    }
}

enum HomeFoldMetrics {
    static let inset: CGFloat = 16
}
