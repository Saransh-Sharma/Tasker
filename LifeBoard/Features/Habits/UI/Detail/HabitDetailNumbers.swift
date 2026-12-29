import LifeBoardDomain
import SwiftUI

/// The last seven days, under the streak.
struct HabitLastSevenDays: View {
    let cells: [HabitDetailCalendarCellViewState]
    let tint: Color

    var body: some View {
        HStack(spacing: 0) {
            ForEach(cells) { cell in
                VStack(spacing: 4) {
                    Text(cell.cell.date, format: .dateTime.weekday(.narrow))
                        .lifeboardFont(.meta)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                    ZStack {
                        HabitDayLineShape(line: cell.line, tint: tint.opacity(0.4))
                        HabitDayMarkGlyph(kind: cell.mark, tint: tint, side: 20)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        // Seven share the width. VoiceOver reads the counts.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last 7 days")
        .accessibilityValue(HabitStreakLines.counts(cells.map(\.mark)))
        .accessibilityIdentifier("habitDetail.last7")
    }
}

/// A name and its number: "This month", "Best streak".
struct HabitNumberRow: View {
    let title: LocalizedStringKey
    let value: String
    let identifier: String

    var body: some View {
        AdaptiveStack {
            Text(title)
                .lifeboardFont(.headline)
                .foregroundStyle(Color.lifeboard(.textPrimary))
            Spacer(minLength: 8)
            Text(value)
                .lifeboardFont(.body)
                .monospacedDigit()
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .contentTransition(.numericText())
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
        .lifeBoardMotion(.contentInsertion, value: value)
    }
}

/// "Saving…" and "Saved", in the page's header or its navigation bar.
struct HabitSaveStatus: View {
    let isLoading: Bool
    let state: TaskDetailAutosaveState

    var body: some View {
        HStack(spacing: 8) {
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Loading")
            }
            AutosaveWhisper(state: state)
        }
    }
}
