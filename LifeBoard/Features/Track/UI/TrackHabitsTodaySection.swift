import SwiftUI

/// Home's habit cards, logging included, on Track's own stack.
///
/// Habits are what most visits to Track are for. They used to be a number
/// halfway down, with logging a screen away.
struct TrackHabitsTodaySection: View {
    let router: AppRouter
    @Environment(\.homeHabitsToday) private var habitsToday
    @Environment(\.colorScheme) private var colorScheme
    @Environment(PresentationPreferences.self) private var preferences

    var body: some View {
        if let habitsToday, habitsToday.isAvailable() {
            HomeHabitsTodaySection(
                router: router,
                palette: DaypartTokens.appearancePalette(for: preferences.resolvedDaypart(), colorScheme: colorScheme),
                destination: .track,
                viewModel: habitsToday.makeViewModel()
            )
        }
    }
}

/// Insights, from where the history behind it is read.
struct TrackInsightsRow: View {
    let router: AppRouter

    var body: some View {
        Button { router.select(.insights) } label: {
            TrackModuleRow(
                String(localized: "Insights"),
                detail: String(localized: "Patterns across your days"),
                symbol: Destination.insights.systemImage
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("track.history.insights")
    }
}
