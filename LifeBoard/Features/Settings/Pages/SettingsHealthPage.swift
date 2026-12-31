import SwiftUI

/// What LifeBoard saves to Apple Health, and the last sync.
struct SettingsHealthPage: View {
    @Environment(\.lifeboardTokens) private var tokens
    @State private var healthStore = HealthCoordinator.shared.connectionStore

    private var spacing: SemanticSpacingTokens { tokens.spacing }

    var body: some View {
        SettingsPageStack {
            Text("Saves new logs to Apple Health.")
                .lifeboardFont(.callout)
                .foregroundStyle(Color.lifeboard(.textSecondary))

            SettingsCard(active: healthStore.lastSuccessfulSync != nil) {
                VStack(spacing: SettingsMetrics.cardInnerPadding) {
                    ForEach(HealthDomain.allCases.filter(\.supportsWriteBack)) { domain in
                        SettingsToggleRow(
                            iconName: domain.symbolName,
                            title: domain.title,
                            subtitle: domain.shareBlurb,
                            isOn: Binding(
                                get: { healthStore.statuses[domain]?.writeEnabled ?? false },
                                set: { enabled in
                                    Task { await healthStore.setWriteEnabled(enabled, for: domain) }
                                }
                            ),
                            tone: healthTone(for: domain),
                            summaryText: healthWriteSummary(for: domain),
                            accessibilityIdentifier: "settings.health.\(domain.rawValue).toggle"
                        )
                        if domain != HealthDomain.allCases.filter(\.supportsWriteBack).last {
                            Divider()
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings.health.writeBack")
            .settingsRowTarget("settings.health.writeBack")
            .enhancedStaggeredAppearance(index: 0)

            SettingsCard {
                VStack(spacing: SettingsMetrics.cardInnerPadding) {
                    SettingsNavigationRow(
                        descriptor: SettingsDestinationDescriptor(
                            iconName: "arrow.triangle.2.circlepath",
                            title: healthStore.isRefreshing ? "Syncing…" : "Sync now",
                            subtitle: healthSyncSubtitle,
                            trailingStatus: healthStore.lastSuccessfulSync?.formatted(date: .abbreviated, time: .shortened),
                            tone: .accent,
                            accessibilityIdentifier: "settings.health.sync"
                        ),
                        action: { Task { await healthStore.syncNow() } }
                    )
                    .settingsRowTarget("settings.health.sync")

                    Divider()

                    SettingsNavigationRow(
                        descriptor: SettingsDestinationDescriptor(
                            iconName: "gear",
                            title: "Health access",
                            subtitle: "Opens the Settings app.",
                            tone: .neutral,
                            accessibilityIdentifier: "settings.health.recovery"
                        ),
                        action: { PermissionRecoveryCard.openSystemSettings() }
                    )
                    .settingsRowTarget("settings.health.recovery")
                }
            }
            .enhancedStaggeredAppearance(index: 1)
        }
    }

    private func healthWriteSummary(for domain: HealthDomain) -> String {
        guard let status = healthStore.statuses[domain] else { return "Not connected" }
        if status.hasPartialWriteAuthorization { return "Partial" }
        if status.writeAuthorizations.values.contains(.denied) { return "Denied" }
        if status.writeAuthorizations.values.allSatisfy({ $0 == .authorized }) { return "Allowed" }
        return "Not requested"
    }

    private func healthTone(for domain: HealthDomain) -> SettingsTone {
        let summary = healthWriteSummary(for: domain)
        if summary == "Allowed" { return .success }
        if summary == "Denied" || summary == "Partial" { return .warning }
        return .neutral
    }

    private var healthSyncSubtitle: String {
        if healthStore.nonSensitiveErrorCode != nil {
            return String(localized: "Couldn’t finish the last sync. Nothing was lost.")
        }
        return String(localized: "Works offline.")
    }
}
