import SwiftUI

struct ProductTelemetrySettingsCard: View {
    @Binding var isEnabled: Bool

    var body: some View {
        SettingsCard {
            SettingsToggleRow(
                iconName: "chart.bar.xaxis",
                title: "Share usage data",
                subtitle: "Screens and error codes only. Never your content.",
                isOn: Binding(
                    get: { isEnabled },
                    set: {
                        isEnabled = $0
                        ProductTelemetry.isEnabled = $0
                    }
                ),
                accessibilityIdentifier: "settings.privacy.productTelemetry.toggle"
            )
            #if DEBUG
            if isEnabled && RetentionPilot.shared.showLocalDiagnostics {
                LocalRetentionStatus()
            }
            #endif
        }
    }
}

#if DEBUG
/// Inspect the pilot on the device without exposing action or retry keys.
private struct LocalRetentionStatus: View {
    @State private var achieved: Set<RetentionMilestones.Name> = []

    private let labels: [(RetentionMilestones.Name, String)] = [
        (.start, "Eligible setup"), (.activated, "First session"), (.firstMinute, "First minute"),
        (.dayZero, "Day 0"), (.dayOne, "Day 1"), (.usefulWeek, "Useful first week"),
        (.daySeven, "Day 7"), (.weekFour, "Week 4"), (.weekFourTwice, "Two days in week 4")
    ]

    var body: some View {
        DisclosureGroup("Local retention pilot · Debug") {
            VStack(alignment: .leading, spacing: 8) {
                Text("This device only. No retention data is sent.")
                ForEach(labels, id: \.0) { name, label in
                    Label(label, systemImage: achieved.contains(name) ? "checkmark.circle.fill" : "circle")
                        .accessibilityValue(achieved.contains(name) ? "Observed" : "Not observed")
                }
                Button("Refresh") { refresh() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onAppear { refresh() }
        }
    }

    private func refresh() {
        achieved = Set(RetentionPilot.shared.snapshot().map(\.name))
    }
}
#endif
