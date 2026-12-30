import SwiftUI

/// Eva's page. "Where Eva runs" comes first: it is the choice people come for,
/// and it used to sit four taps down.
struct SettingsEvaPage: View {
    @ObservedObject var viewModel: SettingsViewModel
    let onNavigate: (SettingsDetailRoute) -> Void
    @Environment(\.lifeboardTokens) private var tokens
    @State private var account = EvaCloudAccountState.shared
    /// E5: Eva is the companion; the sprite personas are an opt-in under a closed disclosure.
    @State private var showsPersonaPicker = false

    private var spacing: SemanticSpacingTokens { tokens.spacing }

    var body: some View {
        SettingsPageStack {
            SettingsEvaRunsOnCard(appManager: viewModel.assistantAppManager, onNavigate: onNavigate)
                .settingsRowTarget("settings.eva.runsOn")
                .enhancedStaggeredAppearance(index: 0)

            SettingsCard {
                VStack(spacing: 0) {
                    cloudRow
                    chatRow
                    memoryRow
                }
            }
            .enhancedStaggeredAppearance(index: 1)

            SettingsCard {
                identityCard
            }
            .settingsRowTarget("settings.chiefOfStaff.card")
            .enhancedStaggeredAppearance(index: 2)

            SettingsCard {
                personaDisclosure
            }
            .settingsRowTarget("settings.chiefOfStaff.persona.disclosure")
            .enhancedStaggeredAppearance(index: 3)
        }
    }

    private var cloudFact: String {
        guard account.isAuthenticated else { return String(localized: "Off") }
        guard let quota = account.quota else { return String(localized: "Connected") }
        return String(localized: "\(quota.remaining) left")
    }

    private var cloudRow: some View {
        SettingsNavigationRow(
            descriptor: SettingsDestinationDescriptor(
                iconName: "cloud.fill",
                title: String(localized: "Cloud"),
                subtitle: "",
                trailingStatus: cloudFact,
                tone: account.canUseCloud ? .success : .accent,
                accessibilityIdentifier: "settings.eva.cloud"
            ),
            action: { onNavigate(.evaCloud) }
        )
    }

    private var chatRow: some View {
        SettingsNavigationRow(
            descriptor: SettingsDestinationDescriptor(
                iconName: "bubble.left.and.bubble.right.fill",
                title: String(localized: "Chat behavior"),
                subtitle: "",
                tone: .accent,
                accessibilityIdentifier: "settings.aiAssistant.chats.row"
            ),
            action: { onNavigate(.chats) }
        )
    }

    private var memoryRow: some View {
        SettingsNavigationRow(
            descriptor: SettingsDestinationDescriptor(
                iconName: "person.text.rectangle.fill",
                title: String(localized: "Personal memory"),
                subtitle: "",
                trailingStatus: SettingsFacts.memory(count: EvaMemoryDefaultsStoreV3.load().statements.count),
                tone: .accent,
                accessibilityIdentifier: "settings.eva.memory"
            ),
            action: { onNavigate(.evaMemory) }
        )
    }

    private var personaDisclosure: some View {
        DisclosureGroup(isExpanded: $showsPersonaPicker) {
            MascotPersonaSelector(
                selectedID: viewModel.selectedMascotID,
                cardAccessibilityPrefix: "settings.chiefOfStaff.persona",
                onSelect: viewModel.selectChiefOfStaffMascot
            )
            .padding(.top, 8)
        } label: {
            Text("Change companion")
                .font(.lifeboard(.bodyEmphasis))
                .foregroundStyle(Color.lifeboard(.textPrimary))
        }
        .tint(Color.lifeboard(.accentPrimary))
        .accessibilityIdentifier("settings.chiefOfStaff.persona.disclosure")
    }

    private var identityCard: some View {
        HStack(alignment: .center, spacing: spacing.s12) {
            DecorImage(asset: .thinkingCup, size: 58, opacity: 0.92)
            VStack(alignment: .leading, spacing: spacing.s4) {
                Text(viewModel.selectedMascotPersona.displayName)
                    .font(.lifeboard(.headline))
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .accessibilityIdentifier("settings.chiefOfStaff.name")
                Text("Your assistant")
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.chiefOfStaff.card")
        .accessibilityLabel("\(viewModel.selectedMascotPersona.displayName), your assistant")
    }
}
