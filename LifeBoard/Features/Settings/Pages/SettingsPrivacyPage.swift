import SwiftUI

/// Every privacy control in one place. Each is still where it was too: in the
/// journal, on Eva's Cloud page and on the Health page.
struct SettingsPrivacyPage: View {
    private struct JournalSession: Identifiable {
        let id = UUID()
        let controller: JournalPrivacyController
    }

    let journalIsLocked: Bool
    let onNavigate: (SettingsDetailRoute) -> Void
    /// The lock may have changed inside the sheet.
    let onJournalPrivacyClosed: () -> Void

    @Environment(\.openURL) private var openURL
    @AppStorage(ProductTelemetry.enabledKey) private var productTelemetryEnabled = true
    @State private var account = EvaCloudAccountState.shared
    @State private var journalSession: JournalSession?
    @State private var isExporting = false
    @State private var isDeleting = false

    var body: some View {
        SettingsPageStack {
            SettingsCard {
                VStack(spacing: 0) {
                    row(
                        "settings.privacy.journal", String(localized: "Journal privacy"), "book.closed.fill",
                        fact: journalIsLocked ? String(localized: "Locked") : String(localized: "Unlocked"),
                        action: openJournalPrivacy
                    )
                    row(
                        "settings.privacy.evaSharing", String(localized: "What Eva can use"), "sparkles",
                        fact: sharingFact,
                        action: { onNavigate(.evaCloud) }
                    )
                    row(
                        "settings.privacy.evaChats", String(localized: "Chat history"), "bubble.left.and.bubble.right.fill",
                        action: { onNavigate(.evaChatData) }
                    )
                    if V2FeatureFlags.healthIntegrationsV1Enabled {
                        row(
                            "settings.privacy.health", String(localized: "Health sharing"), "heart.text.square.fill",
                            action: { onNavigate(.health) }
                        )
                    }
                }
            }
            .enhancedStaggeredAppearance(index: 0)

            ProductTelemetrySettingsCard(isEnabled: $productTelemetryEnabled)
                .settingsRowTarget("settings.privacy.productTelemetry.toggle")
                .enhancedStaggeredAppearance(index: 1)

            SettingsCard {
                VStack(spacing: 0) {
                    row(
                        "settings.privacy.exportEverything", String(localized: "Export everything"), "square.and.arrow.up",
                        action: { isExporting = true }
                    )
                    row(
                        "settings.privacy.deleteEverything", String(localized: "Delete everything"), "trash",
                        action: { isDeleting = true }
                    )
                }
            }
            .enhancedStaggeredAppearance(index: 2)
            // No route opens either one: a link, a widget or Eva cannot.
            .sheet(isPresented: $isExporting) { ExportEverythingSheet() }
            .background { Color.clear.sheet(isPresented: $isDeleting) { DeleteEverythingSheet() } }

            SettingsCard {
                row(
                    "settings.privacyPolicy.row", String(localized: "Privacy policy"), "hand.raised.fill",
                    action: { openURL(LifeBoardLegalLinks.privacyPolicy) }
                )
            }
            .enhancedStaggeredAppearance(index: 3)
        }
        .sheet(item: $journalSession, onDismiss: onJournalPrivacyClosed) { session in
            JournalPrivacySettingsView(
                controller: session.controller,
                // Backups are made in the journal itself.
                onCreateBackup: openJournal,
                onImportBackup: openJournal
            )
        }
    }

    /// How many of the optional kinds of data Eva may use, once connected.
    private var sharingFact: String {
        guard account.isAuthenticated, let consent = account.consent else { return String(localized: "Eva is off") }
        // A locked journal is not read, whatever its switch says.
        let count = consent.grants.filter { $0 != .journal || journalIsLocked == false }.count
        return String(localized: "\(count) of \(EvaConsentPolicy.Grant.allCases.count) on")
    }

    private func row(
        _ id: String,
        _ title: String,
        _ icon: String,
        fact: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        SettingsNavigationRow(
            descriptor: SettingsDestinationDescriptor(
                iconName: icon,
                title: title,
                subtitle: "",
                trailingStatus: fact,
                tone: .neutral,
                accessibilityIdentifier: id
            ),
            action: action
        )
        .settingsRowTarget(id)
    }

    /// These settings can turn the lock off, so they open behind it, as they
    /// do in the journal.
    private func openJournalPrivacy() {
        Task { @MainActor in
            let controller = JournalPrivacyController()
            guard await controller.canOpenSettings() else { return }
            journalSession = JournalSession(controller: controller)
        }
    }

    private func openJournal() {
        journalSession = nil
        guard let url = URL(string: "lifeboard://journal") else { return }
        openURL(url)
    }
}
