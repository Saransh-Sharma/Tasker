public extension Destination {
    /// The four tabs. Insights and Eva are still whole screens with their own
    /// stacks, opened from where they are wanted: Insights from Track, Eva from
    /// the header of every tab and the composer.
    static let dock: [Destination] = [.home, .plan, .track, .journal]

    /// The screens the tab container holds: the dock, plus the one screen
    /// outside it that is open. Never more than five, which is where the
    /// system starts folding tabs into its own "More" list.
    static func mounted(selected: Destination) -> [Destination] {
        dock + [dock.contains(selected) ? .eva : selected]
    }

    /// The tab that reads as current. Insights belongs to Track; Eva to none.
    var dockSelection: Destination? {
        switch self {
        case .home, .plan, .track, .journal: return self
        case .insights: return .track
        case .eva: return nil
        }
    }
}
