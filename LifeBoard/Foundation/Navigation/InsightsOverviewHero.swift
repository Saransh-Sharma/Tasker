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
        InsightHiddenCard(title: String(localized: "Insight hidden")) {
            EvaInsightStateStore.restore(insightID: window.id)
            stateRevision += 1
        }
        .accessibilityIdentifier("insights.interpretation.hidden")
    }
}

/// What stands where a hidden insight was, with the way back.
private struct InsightHiddenCard: View {
    let title: String
    let restore: () -> Void

    var body: some View {
        SurfaceCard {
            HStack {
                Text(title)
                    .lifeboardFont(.support)
                Spacer()
                Button("Restore", action: restore)
                    .minimumHitTarget()
            }
        }
        .accessibilityElement(children: .contain)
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
    let comparisons: [InsightHabitComparison]

    /// The store is not observable; this re-reads it after a tap here.
    @State private var stateRevision = 0

    var body: some View {
        let hidden = hiddenIDs
        if let shown = InsightHabitComparison.firstShown(of: comparisons, hidden: hidden) {
            InsightHabitComparisonCard(
                comparison: shown,
                hasHidden: comparisons.contains { hidden.contains($0.id) },
                hide: { hide(shown) },
                restoreHidden: restoreAll
            )
            // "Why?" starts closed for the next habit.
            .id(shown.id)
        } else if comparisons.isEmpty == false {
            InsightHiddenCard(title: String(localized: "Comparison hidden"), restore: restoreAll)
                .accessibilityIdentifier("insights.habitComparison.hidden")
        }
    }

    private var hiddenIDs: Set<String> {
        _ = stateRevision
        return EvaInsightStateStore.load().dismissedInsightIDs
    }

    private func hide(_ comparison: InsightHabitComparison) {
        EvaInsightStateStore.dismiss(insightID: comparison.id, kind: InsightHabitComparison.hiddenKind)
        Haptic.pick.play()
        stateRevision += 1
    }

    private func restoreAll() {
        for comparison in comparisons { EvaInsightStateStore.restore(insightID: comparison.id) }
        stateRevision += 1
    }
}

private struct InsightHabitComparisonCard: View {
    let comparison: InsightHabitComparison
    let hasHidden: Bool
    let hide: () -> Void
    let restoreHidden: () -> Void

    @State private var showsWhy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                SectionHeader(comparison.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                menu
            }
            Text(comparison.detail)
                .lifeboardFont(.body)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("insights.habitComparison.detail")
            whyButton
            if showsWhy {
                InsightHabitComparisonDays(rows: comparison.whyRows)
                    .transition(.opacity)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardClaySurface(.raised)
        .lifeBoardMotion(.localState, value: showsWhy)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights.habitComparison")
    }

    private var whyButton: some View {
        Button {
            Haptic.pick.play()
            showsWhy.toggle()
        } label: {
            HStack(spacing: 8) {
                Text("Why?")
                Image(systemName: showsWhy ? "chevron.up" : "chevron.down")
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.lifeBoardChip)
        .accessibilityValue(showsWhy ? Text("Expanded") : Text("Collapsed"))
        .accessibilityIdentifier("insights.habitComparison.why")
    }

    private var menu: some View {
        Menu {
            Button("Hide", systemImage: "eye.slash", action: hide)
                .accessibilityIdentifier("insights.habitComparison.hide")
            if hasHidden {
                Button("Show hidden", systemImage: "eye", action: restoreHidden)
                    .accessibilityIdentifier("insights.habitComparison.showHidden")
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("insights.habitComparison.menu")
    }
}

/// The dates on each side, with a dot on the ones that had focus.
private struct InsightHabitComparisonDays: View {
    let rows: [InsightWindow.WhyRow]

    @ScaledMetric(relativeTo: .body) private var markSize: CGFloat = 12
    @ScaledMetric(relativeTo: .body) private var cellWidth: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 8) {
                    Text(row.title)
                        .lifeboardFont(.support)
                        .foregroundStyle(Color.lifeboard(.textPrimary))
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: cellWidth), spacing: 8, alignment: .leading)],
                        alignment: .leading,
                        spacing: 8
                    ) {
                        ForEach(row.marks) { cell(for: $0) }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.title)
                .accessibilityValue(spoken(row))
            }
            HStack(spacing: 8) {
                mark(isCounted: true)
                Text("Focus")
            }
            .lifeboardFont(.meta)
            .foregroundStyle(Color.lifeboard(.textSecondary))
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights.habitComparison.days")
    }

    private func cell(for item: InsightHabitComparison.Mark) -> some View {
        HStack(spacing: 4) {
            mark(isCounted: item.isCounted)
            Text(Self.date(item.day))
                .lifeboardFont(.meta)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .monospacedDigit()
        }
    }

    /// Shape, not colour, tells a day with focus from the rest.
    @ViewBuilder
    private func mark(isCounted: Bool) -> some View {
        Group {
            if isCounted {
                Circle().fill(Color.lifeboard(.textPrimary))
            } else {
                Capsule().fill(Color.lifeboard(.textTertiary)).frame(height: 2)
            }
        }
        .frame(width: markSize, height: markSize)
    }

    /// Every date is spoken, the ones with focus first.
    private func spoken(_ row: InsightWindow.WhyRow) -> String {
        let focus = row.marks.filter(\.isCounted).map { Self.date($0.day) }
        let rest = row.marks.filter { $0.isCounted == false }.map { Self.date($0.day) }
        var parts: [String] = []
        if focus.isEmpty == false {
            parts.append(String(localized: "Focus: \(focus.formatted(.list(type: .and)))"))
        }
        if rest.isEmpty == false {
            parts.append(String(localized: "No focus: \(rest.formatted(.list(type: .and)))"))
        }
        return parts.joined(separator: ". ")
    }

    private static func date(_ day: Date) -> String {
        day.formatted(.dateTime.month(.abbreviated).day())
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
