import LifeBoardDomain
import Observation
import SwiftUI

/// The "…" in a tile's header: the one way a tile offers to rearrange Home.
///
/// It replaced a long press on the whole card, which a held finger on a task
/// row also set off.
struct HomeTileMenu: View {
    let title: String
    let kind: DashboardWidgetKind
    let palette: DaypartPalette
    /// The task card can also look at another day.
    var onShowOtherDays: (() -> Void)?
    let onCustomize: () -> Void

    var body: some View {
        Menu {
            if let onShowOtherDays {
                Button("Other days", systemImage: "calendar", action: onShowOtherDays)
            }
            Button("Customize Home", systemImage: "slider.horizontal.3", action: onCustomize)
                .accessibilityIdentifier("home.tile.customize")
        } label: {
            Image(systemName: "ellipsis")
                .lifeboardFont(.support)
                .foregroundStyle(palette.color(for: .foregroundSecondary))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Options for \(title)")
        .accessibilityIdentifier("home.tile.options.\(kind.rawValue)")
    }
}

/// Lets a surface beside Home start customizing it. Glance cards have no header
/// for a "…", so the display panel offers it for them; the panel is drawn by
/// the shell and cannot reach Home's own store.
@MainActor
@Observable
final class HomeCustomizationRequest {
    static let shared = HomeCustomizationRequest()
    private(set) var count = 0

    func send() { count &+= 1 }
}
