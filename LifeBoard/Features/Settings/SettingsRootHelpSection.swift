import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Support, setup, the legal pages and the version.
struct SettingsHelpPage: View {
    @ObservedObject var viewModel: SettingsViewModel
    let onNavigate: (SettingsDetailRoute) -> Void
    @Environment(\.openURL) private var openURL
    @State private var copiedVersion = false

    private var appVersionText: String {
        "v\(viewModel.appVersion) (\(viewModel.buildNumber))"
    }

    var body: some View {
        SettingsPageStack {
            SettingsCard {
                VStack(spacing: 0) {
                    SettingsNavigationRow(
                        descriptor: SettingsDestinationDescriptor(
                            iconName: "questionmark.circle.fill",
                            title: "Contact support",
                            subtitle: "",
                            tone: .neutral,
                            accessibilityIdentifier: "settings.support.row"
                        ),
                        action: { openURL(LifeBoardLegalLinks.support) }
                    )
                    .settingsRowTarget("settings.support.row")
                    SettingsNavigationRow(
                        descriptor: SettingsDestinationDescriptor(
                            iconName: "arrow.clockwise.circle.fill",
                            title: "Replay setup",
                            subtitle: "",
                            tone: .neutral,
                            accessibilityIdentifier: "settings.onboarding.restartButton"
                        ),
                        action: viewModel.restartOnboarding
                    )
                    .settingsRowTarget("settings.onboarding.restartButton")
                }
            }
            .enhancedStaggeredAppearance(index: 0)

            SettingsCard {
                VStack(spacing: 0) {
                    SettingsNavigationRow(
                        descriptor: SettingsDestinationDescriptor(
                            iconName: "doc.plaintext.fill",
                            title: "Terms of use",
                            subtitle: "",
                            tone: .neutral,
                            accessibilityIdentifier: "settings.terms.row"
                        ),
                        action: { openURL(LifeBoardLegalLinks.termsOfUse) }
                    )
                    .settingsRowTarget("settings.terms.row")
                    SettingsNavigationRow(
                        descriptor: SettingsDestinationDescriptor(
                            iconName: "doc.text.fill",
                            title: "Acknowledgements",
                            subtitle: "",
                            tone: .neutral,
                            accessibilityIdentifier: "settings.acknowledgements.row"
                        ),
                        action: { onNavigate(.notices) }
                    )
                }
            }
            .enhancedStaggeredAppearance(index: 1)

            SettingsCard {
                // A fact with a Copy button, not a row that looks like it
                // opens something and then silently copies.
                HStack(spacing: SwiftUITokens.spacing.s12) {
                    HStack(alignment: .top, spacing: SwiftUITokens.spacing.s12) {
                        SettingsRowIcon(iconName: "info.circle.fill", tone: .neutral)
                        VStack(alignment: .leading, spacing: SwiftUITokens.spacing.s4) {
                            Text("App version")
                                .font(.lifeboard(.bodyStrong))
                                .foregroundStyle(Color.lifeboard(.textPrimary))
                            Text(appVersionText)
                                .font(.lifeboard(.callout))
                                .foregroundStyle(Color.lifeboard(.textSecondary))
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("settings.appVersionRow")

                    Spacer(minLength: SwiftUITokens.spacing.s8)

                    #if os(iOS)
                    Button(copiedVersion ? "Copied" : "Copy") {
                        UIPasteboard.general.string = appVersionText
                        Haptic.pick.play()
                        copiedVersion = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.4))
                            copiedVersion = false
                        }
                    }
                    .buttonStyle(.lifeBoardChip)
                    .lifeBoardMotion(.localState, value: copiedVersion)
                    .accessibilityLabel(copiedVersion ? "Copied" : "Copy app version")
                    .accessibilityIdentifier("settings.appVersionRow.copy")
                    #endif
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .settingsRowTarget("settings.appVersionRow")
            .enhancedStaggeredAppearance(index: 2)
        }
    }
}

/// Where the in-app legal and support rows go. App Review requires a privacy
/// policy reachable inside the app; the terms are Apple's standard EULA.
enum LifeBoardLegalLinks {
    static let support = URL(string: "https://getlifeboard.app/support/")!
    static let privacyPolicy = URL(string: "https://getlifeboard.app/privacy/")!
    static let termsOfUse = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}
