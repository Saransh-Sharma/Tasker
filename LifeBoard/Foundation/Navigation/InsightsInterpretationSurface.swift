import LifeBoardUI
import SwiftUI

/// Overview's hero: one claim, the days behind it, and Eva.
///
/// "Why?" opens in place, so the claim and its days are read together. Hide
/// sits in the menu because a hero has one primary action and one quiet one.
struct InsightsInterpretationSurface: View {
    let window: InsightWindow
    /// Shown only when some records are incomplete.
    var completenessNote: String?
    let askEva: () -> Void
    let hide: () -> Void

    @State private var showsWhy = false
    @Environment(PresentationPreferences.self) private var preferences
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = DaypartTokens.appearancePalette(for: preferences.resolvedDaypart(), colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Text(window.claim)
                    .lifeboardFont(.title1)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("insights.interpretation.claim")
                menu
            }
            if let completenessNote {
                Label(completenessNote, systemImage: "checkmark.shield")
                    .lifeboardFont(.caption2)
                    .foregroundStyle(Color.lifeboard(.textTertiary))
            }
            AdaptiveStack(spacing: 12) {
                whyButton
                askEvaButton
            }
            if showsWhy {
                InsightsWhyRows(window: window)
                    .transition(.opacity)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardHeroSurface(palette: palette)
        .lifeBoardMotion(.localState, value: showsWhy)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights.interpretation")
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
        }
        .buttonStyle(.lifeBoardPrimaryCompact)
        .accessibilityValue(showsWhy ? Text("Expanded") : Text("Collapsed"))
        .accessibilityIdentifier("insights.interpretation.why")
    }

    private var askEvaButton: some View {
        Button(action: askEva) {
            Label("Ask \(AssistantIdentityText.currentSnapshot().displayName)", systemImage: "sparkles")
                .lifeboardFont(.button)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .padding(.horizontal, 20)
                .frame(minHeight: 48)
        }
        .buttonStyle(.lifeBoardClay(.raised, cornerRadius: Radius.pill))
        .accessibilityIdentifier("insights.interpretation.askEva")
    }

    private var menu: some View {
        Menu {
            Button("Hide insight", systemImage: "eye.slash", action: hide)
                .accessibilityIdentifier("insights.interpretation.dismiss")
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("insights.interpretation.menu")
    }
}

/// The claim's days over the days before them, one mark a day.
struct InsightsWhyRows: View {
    let window: InsightWindow

    @ScaledMetric(relativeTo: .body) private var markSize: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(window.whyRows()) { row in
                AdaptiveStack(spacing: 12, stackedSpacing: 8) {
                    Text(row.title)
                        .lifeboardFont(.support)
                        .foregroundStyle(Color.lifeboard(.textPrimary))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 8) {
                        ForEach(row.marks) { mark(for: $0) }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.title)
                .accessibilityValue(spoken(row))
            }
            Text(window.basis)
                .lifeboardFont(.meta)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights.why")
    }

    /// Shape, not colour, tells a counted day from the rest.
    @ViewBuilder
    private func mark(for mark: InsightWindow.WhyRow.Mark) -> some View {
        Group {
            if mark.isCounted {
                Circle().fill(Color.lifeboard(.textPrimary))
            } else {
                Capsule().fill(Color.lifeboard(.textTertiary)).frame(height: 2)
            }
        }
        .frame(width: markSize, height: markSize)
    }

    private func spoken(_ row: InsightWindow.WhyRow) -> String {
        let counted = row.marks.filter(\.isCounted)
        let names = counted.map { $0.day.formatted(.dateTime.weekday(.wide)) }
        let total = String(localized: "\(counted.count) of \(row.marks.count) days")
        return names.isEmpty ? total : "\(total): \(names.formatted(.list(type: .and)))"
    }
}
