import SwiftUI

/// The row a search result stands for, handed to the page that draws it: a
/// route names the page and nothing smaller.
@MainActor
@Observable
final class SettingsRowReveal {
    static let shared = SettingsRowReveal()

    /// How long a request waits for its page. The tap opens the page at once,
    /// so a later visit is a visit of its own and must not jump.
    static let lifetime: TimeInterval = 2

    /// Moves with every request, so a page already open answers a second one.
    private(set) var requestID = 0
    @ObservationIgnored private var pending: (row: SettingsRowEntry, madeAt: Date)?

    /// Remembers a row that sits on its page. A result that is a page of its
    /// own, or that opens one, has no row to find.
    func request(_ row: SettingsRowEntry, now: Date = Date()) {
        let isOnItsPage = row.opens == nil && SettingsRowCatalog.pages.contains(row) == false
        pending = isOnItsPage ? (row, now) : nil
        requestID += 1
    }

    /// The row to find on `page`, once.
    func take(on page: SettingsDetailRoute, now: Date = Date()) -> String? {
        guard let pending else { return nil }
        guard now.timeIntervalSince(pending.madeAt) <= Self.lifetime else {
            self.pending = nil
            return nil
        }
        // Beside the list on iPad, the page being left can ask first.
        guard pending.row.page == page else { return nil }
        self.pending = nil
        return pending.row.id
    }
}

extension EnvironmentValues {
    /// The row a search just opened, while it is marked.
    @Entry var markedSettingsRow: String?
}

private struct SettingsRowTarget: ViewModifier {
    let rowID: String
    @Environment(\.markedSettingsRow) private var markedRow

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Color.lifeboard(.accentPrimary), lineWidth: 2)
                    .opacity(markedRow == rowID ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .lifeBoardMotion(.localState, value: markedRow == rowID)
            .id(rowID)
    }
}

extension View {
    /// Lets search scroll to this row and mark it. `rowID` is the row's
    /// accessibility identifier.
    func settingsRowTarget(_ rowID: String) -> some View {
        modifier(SettingsRowTarget(rowID: rowID))
    }
}
