import SwiftUI
import LifeBoardUI

/// One task still on today: its name, its estimate and where it goes.
struct FitTaskRow: View {
    let task: PlanningTaskSummary
    let destination: MoveDestination
    let startsFocus: Bool
    /// Tomorrow's first event, for a task that goes there.
    let firstTomorrow: PlanningFixedCommitment?
    let offersEstimate: Bool
    let onSetEstimate: (TimeInterval) -> Void
    let onMove: (MoveDestination) -> Void
    let onPickDay: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .lifeboardFont(.body)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                if offersEstimate { estimateMenu } else { fact(FitCopy.estimate(task)) }
                if destination == .tomorrow, let firstTomorrow {
                    fact(FitCopy.fixed(firstTomorrow))
                        .accessibilityLabel(Text("Tomorrow, \(FitCopy.fixed(firstTomorrow))"))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            menu
        }
        .frame(minHeight: 48)
    }

    private func fact(_ text: String) -> some View {
        Text(text)
            .lifeboardFont(.support)
            .monospacedDigit()
            .foregroundStyle(Color.lifeboard(.textSecondary))
    }

    private var estimateMenu: some View {
        Menu {
            ForEach(FitCopy.estimateChoices, id: \.self) { duration in
                Button(LifeBoardDuration.text(seconds: duration)) {
                    Haptic.pick.play()
                    onSetEstimate(duration)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(FitCopy.estimate(task))
                    .lifeboardFont(.support)
                    .monospacedDigit()
                Image(systemName: "chevron.down")
                    .lifeboardFont(.caption2)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Time for \(task.title)")
        .accessibilityValue(FitCopy.estimate(task))
        .accessibilityIdentifier("plan.fit.estimate.\(task.id.uuidString)")
    }

    private var layout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    private var menu: some View {
        Menu {
            choice(.today)
            choice(.tomorrow)
            Button(DecisionDestination.pickDay.title, systemImage: DecisionDestination.pickDay.systemImage) {
                Haptic.pick.play()
                onPickDay()
            }
        } label: {
            HStack(spacing: 4) {
                Text(FitCopy.destination(destination, startsFocus: startsFocus))
                    .lifeboardFont(.buttonSmall)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.down")
                    .lifeboardFont(.caption2)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(task.title)
        .accessibilityValue(FitCopy.destination(destination, startsFocus: startsFocus))
        .accessibilityIdentifier("plan.fit.destination.\(task.id.uuidString)")
    }

    private func choice(_ place: MoveDestination) -> some View {
        Button(place.title, systemImage: place.systemImage) {
            Haptic.pick.play()
            onMove(place)
        }
    }
}
