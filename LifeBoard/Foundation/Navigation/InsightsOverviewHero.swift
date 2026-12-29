import LifeBoardUI
import SwiftUI

/// The top of Overview: the claim, the early card before there are two weeks
/// to compare, or the way back to an insight that was hidden.
struct InsightsOverviewHero: View {
    let window: InsightWindow
    let completenessNote: String?
    let askEva: () -> Void

    /// The store is not observable; this re-reads it after a tap here.
    @State private var stateRevision = 0

    var body: some View {
        if window.isEarly {
            InsightsEarlyCard(window: window)
        } else if isHidden {
            hiddenCard
        } else {
            InsightsInterpretationSurface(
                window: window,
                completenessNote: completenessNote,
                askEva: askEva,
                hide: {
                    EvaInsightStateStore.dismiss(insightID: window.id, kind: "insights_overview")
                    Haptic.pick.play()
                    stateRevision += 1
                }
            )
        }
    }

    private var isHidden: Bool {
        _ = stateRevision
        return EvaInsightStateStore.isDismissed(window.id)
    }

    private var hiddenCard: some View {
        SurfaceCard {
            HStack {
                Text("Insight hidden")
                    .lifeboardFont(.support)
                Spacer()
                Button("Restore") {
                    EvaInsightStateStore.restore(insightID: window.id)
                    stateRevision += 1
                }
                .minimumHitTarget()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights.interpretation.hidden")
    }
}

/// "Day 6 of 14 · Habits on 4 of 6 days"
private struct InsightsEarlyCard: View {
    let window: InsightWindow

    var body: some View {
        Text(window.claim)
            .lifeboardFont(.headline)
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lifeBoardClaySurface(.raised)
            .accessibilityIdentifier("insights.early")
    }
}

/// Focus on a habit's days beside the other days: two counts, no reason given.
struct InsightHabitComparisonSection: View {
    let comparison: InsightHabitComparison

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(comparison.title)
            Text(comparison.detail)
                .lifeboardFont(.body)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardClaySurface(.raised)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("insights.habitComparison")
    }
}

/// Overview on a day with nothing recorded yet, when earlier days still
/// support the claim: one quiet line and the one relevant next step.
struct InsightsQuietTodayRow: View {
    let openTrack: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Nothing logged today")
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
            Spacer(minLength: 8)
            Button("Open Track", action: openTrack)
                .buttonStyle(.lifeBoardChip)
                .frame(minHeight: 44)
                .accessibilityIdentifier("insights.empty.openTrack")
        }
        .padding(16)
        .lifeBoardClaySurface(.resting)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights.overview.quietToday")
    }
}
