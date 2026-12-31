import SwiftUI

/// What the search screen needs. The shell injects it, because files under
/// Features/ may not reach for the composition root. The service is made when
/// the screen first opens, not at launch.
struct SearchCapability: Sendable {
    let makeService: @MainActor @Sendable () -> SearchService
}

extension EnvironmentValues {
    @Entry var search: SearchCapability? = nil
}

extension AppRouter {
    /// Search over the tab in front. Back from a result returns to the list.
    func openSearch() {
        push(.search)
    }
}
