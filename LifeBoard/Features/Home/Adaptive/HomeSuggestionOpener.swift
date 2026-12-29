import Foundation
import LifeBoardDomain

/// Opens what a Home suggestion names, and nothing else. Keeping a suggestion
/// on Home is its own menu item, so a tap never rearranges the dashboard.
@MainActor
enum HomeSuggestionOpener {
    /// Returns the pending push for a candidate with a typed route. One without
    /// a route selects its root at once.
    ///
    /// `navigate` rather than `select` + `push`: it lets the root change finish
    /// before the typed leaf is appended, so a just-popped empty path cannot be
    /// written over the new route.
    @discardableResult
    static func open(candidate: HomeContextCandidate, router: AppRouter) -> _Concurrency.Task<Void, Never>? {
        guard let route = candidate.route else {
            router.select(candidate.destination)
            return nil
        }
        return router.navigate(route, in: candidate.destination)
    }
}
