import SwiftUI

/// What few people need: models, Eva's instructions, connections and repair.
struct SettingsAdvancedPage: View {
    @ObservedObject var viewModel: SettingsViewModel
    let recovery: RecoveryStatus.Health
    let onNavigate: (SettingsDetailRoute) -> Void

    private var recoveryIsFine: Bool { recovery == .healthy || recovery == .working }

    private var instructionsFact: String {
        viewModel.assistantAppManager.systemPrompt == AppManager.defaultSystemPrompt
            ? String(localized: "Default")
            : String(localized: "Custom")
    }

    var body: some View {
        SettingsPageStack {
            SettingsCard {
                VStack(spacing: 0) {
                    row("settings.advanced.models", .models, fact: viewModel.modelsSummary)
                    row("settings.advanced.instructions", .instructions, fact: instructionsFact)
                    row("settings.aiAssistant.row", .llm, title: String(localized: "All Eva settings"))
                    row("settings.advanced.connections", .setupCenter)
                }
            }
            .enhancedStaggeredAppearance(index: 0)

            if V2FeatureFlags.lifeBoardTrustClosureV1Enabled {
                SettingsCard {
                    row(
                        "settings.recoveryCenterRow",
                        .recovery,
                        fact: recoveryIsFine ? String(localized: "Ready") : String(localized: "Check"),
                        tone: recoveryIsFine ? .success : .warning
                    )
                }
                .enhancedStaggeredAppearance(index: 1)
            }

            #if DEBUG
            SettingsCard {
                SettingsNavigationRow(
                    descriptor: SettingsDestinationDescriptor(
                        iconName: "doc.on.clipboard.fill",
                        title: String(localized: "Copy calendar diagnostics"),
                        subtitle: "",
                        tone: .neutral,
                        accessibilityIdentifier: "settings.calendarDiagnostics.copyButton"
                    ),
                    action: viewModel.copyCalendarDiagnostics
                )
            }
            .settingsRowTarget("settings.calendarDiagnostics.copyButton")
            .enhancedStaggeredAppearance(index: 2)
            #endif
        }
    }

    private func row(
        _ id: String,
        _ route: SettingsDetailRoute,
        title: String? = nil,
        fact: String? = nil,
        tone: SettingsTone = .neutral
    ) -> some View {
        SettingsNavigationRow(
            descriptor: SettingsDestinationDescriptor(
                iconName: route.systemImage,
                title: title ?? route.title,
                subtitle: "",
                trailingStatus: fact,
                tone: tone,
                accessibilityIdentifier: id
            ),
            action: { onNavigate(route) }
        )
    }
}

/// The text sent to Eva before every chat. Saved with Save, and only then.
struct SettingsInstructionsPage: View {
    @ObservedObject var appManager: AppManager
    @State private var draft = ""
    @State private var hasLoaded = false

    private var hasChanges: Bool { draft != appManager.systemPrompt }

    var body: some View {
        TextEditor(text: $draft)
            .font(.lifeboard(.callout))
            .keyboardBar()
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .scrollContentBackground(.hidden)
            .padding(16)
            .background(Color.lifeboard(.surfaceSecondary))
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .padding(.horizontal, SettingsMetrics.screenHorizontal)
            .padding(.vertical, 16)
            .accessibilityLabel("Instructions")
            .accessibilityIdentifier("settings.instructions.editor")
            .onAppear(perform: load)
            .toolbar { toolbar }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", action: save)
                .disabled(hasChanges == false)
                .accessibilityIdentifier("settings.instructions.save")
        }
        ToolbarItem(placement: .bottomBar) {
            Button("Reset to default") { draft = AppManager.defaultSystemPrompt }
                .disabled(draft == AppManager.defaultSystemPrompt)
                .accessibilityIdentifier("settings.instructions.reset")
        }
    }

    private func load() {
        guard hasLoaded == false else { return }
        draft = appManager.systemPrompt
        hasLoaded = true
    }

    private func save() {
        appManager.systemPrompt = draft
        Haptic.commit.play()
    }
}
