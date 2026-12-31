import SwiftUI
import UIKit

/// The default occupant of the day's decision slot: how much room is left, and
/// the only entry point to the working-hours composer the budget is derived
/// from.
struct PlanCapacityCard: View {
    let capacity: CapacityBudget
    @Binding var showsWorkingHours: Bool
    var onMakeItFit: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize
    private var capacityLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            capacityLayout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(capacity.overloadDuration > 0 ? "Over capacity" : "Open time")
                        .font(.headline)
                    Text(PlanSectionCopy.loadLabel(capacity))
                        .font(.caption)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                }
                if !typeSize.isAccessibilitySize { Spacer() }
                HStack {
                    Group {
                        if typeSize.isAccessibilitySize {
                            Text(PlanSectionCopy.duration(capacity.usableDuration))
                                .font(.body.monospacedDigit().weight(.semibold))
                                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            NumericRoll(
                                value: capacity.usableDuration / 3_600,
                                fractionDigits: capacity.usableDuration.truncatingRemainder(dividingBy: 3_600) == 0 ? 0 : 1,
                                unit: String(localized: "hr")
                            )
                        }
                    }
                    .accessibilityLabel("\(PlanSectionCopy.duration(capacity.usableDuration)) usable")
                    .boundedToScrollPort()
                    if typeSize.isAccessibilitySize { Spacer() }
                    Button { showsWorkingHours = true } label: {
                        Image(systemName: "slider.horizontal.3")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Working hours")
                }
            }
            ProgressView(value: PlanSectionCopy.loadFraction(capacity))
                .tint(PlanSectionCopy.loadColor(capacity))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityLabel("Planned time")
                .boundedToScrollPort()
            // Capacity says how much room is left; this says how much of the day
            // is left to spend it in. The two together are the actual question.
            CelestialDaypartIndicator()
                .frame(height: 44)
                .accessibilityIdentifier("plan.capacity.daypart")
            capacityLayout {
                Label(
                    "\(PlanSectionCopy.duration(capacity.plannedEstimatedDuration)) planned",
                    systemImage: "checkmark.circle"
                )
                if !typeSize.isAccessibilitySize { Spacer() }
                if capacity.isEstimateIncomplete {
                    Label(
                        capacity.missingEstimateCount == 1
                            ? String(localized: "1 task not estimated")
                            : String(localized: "\(capacity.missingEstimateCount) tasks not estimated"),
                        systemImage: "questionmark.circle"
                    )
                } else {
                    Label("All estimated", systemImage: "checkmark.shield")
                }
            }
            .font(.caption)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .boundedToScrollPort()
            if V2FeatureFlags.evaMakeItFitTodayV1Enabled, let onMakeItFit {
                Button(action: onMakeItFit) {
                    Label(
                        capacity.overloadDuration > 0 ? "Make it fit" : "Adjust today",
                        systemImage: "arrow.left.and.right.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityHint("Deadlines don\u{2019}t change")
                .accessibilityIdentifier("plan.capacity.makeItFit")
            }
        }
        .homeAmbientArtwork(.scheduleCapacity)
        .foundationClayCard(floating: true)
        .accessibilityIdentifier("plan.capacity")
    }
}
