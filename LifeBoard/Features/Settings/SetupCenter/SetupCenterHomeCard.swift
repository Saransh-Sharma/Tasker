import SwiftUI

struct SetupCenterHomeCard: View {
    let onOpen: () -> Void

    @StateObject private var settingsViewModel: SettingsViewModel
    @State private var healthStore: HealthConnectionStore
    @StateObject private var evaAccess = EvaCloudAccessCoordinator.shared
    @State private var providerPreference = EvaProviderRouter.Preference.resolvedStoredPreference()
    @State private var isDismissed = SetupCenterHomeCardPreference.isDismissed
    @State private var interrupted = ConnectionResumeStore.pending
    /// Read once per view identity, not on every body pass: the store decodes
    /// JSON from defaults.
    @State private var hasOptionalJourneyToResume = AppOnboardingStateStore.shared.load().hasOptionalJourneyToResume

    init(
        calendarIntegrationService: CalendarIntegrationService,
        healthStore: HealthConnectionStore,
        onOpen: @escaping () -> Void
    ) {
        _settingsViewModel = StateObject(
            wrappedValue: SettingsViewModel(
                calendarIntegrationService: calendarIntegrationService
            )
        )
        _healthStore = State(initialValue: healthStore)
        self.onOpen = onOpen
    }

    private var status: SetupCenterStatus {
        SetupCenterStatus.resolve(
            calendarAuthorization: settingsViewModel.calendarAuthorizationStatus,
            selectedCalendarCount: SetupCenterStatus.validCalendarSelectionCount(
                selectedIDs: settingsViewModel.selectedCalendarIDs,
                availableIDs: settingsViewModel.calendarService.snapshot.availableCalendars.map(\.id)
            ),
            calendarIsLoading: settingsViewModel.calendarService.snapshot.isLoading,
            calendarError: settingsViewModel.calendarService.snapshot.errorMessage,
            healthStatuses: healthStore.statuses,
            healthHasObservableData: healthStore.aggregates.isEmpty == false,
            healthIsRefreshing: healthStore.isRefreshing,
            healthErrorCode: healthStore.nonSensitiveErrorCode,
            healthPresentation: healthStore.presentation,
            evaAccessState: evaAccess.state,
            evaUsesOfflineProvider: providerPreference == .offline,
            offlineModelReady: offlineModelReady
        )
    }

    private var offlineModelReady: Bool {
        guard let current = settingsViewModel.assistantAppManager.currentModelName else { return false }
        return settingsViewModel.assistantAppManager.installedModels.contains(current)
    }

    var body: some View {
        Group {
        if (hasOptionalJourneyToResume || !interrupted.isEmpty), !isDismissed, !status.allRowsHandled {
            HStack(spacing: SwiftUITokens.spacing.s12) {
                Button(action: onOpen) {
                    HStack(spacing: SwiftUITokens.spacing.s12) {
                        SettingsRowIcon(iconName: "slider.horizontal.3", tone: .accent)

                        VStack(alignment: .leading, spacing: SwiftUITokens.spacing.s4) {
                            Text("Resume setup")
                                .lifeboardFont(.bodyStrong)
                                .foregroundStyle(Color.lifeboard(.textPrimary))
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .foregroundStyle(Color.lifeboard(.textQuaternary))
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.setupCenter.open")

                Button {
                    SetupCenterHomeCardPreference.dismiss()
                    isDismissed = true
                    Task { await ProductTelemetry.shared.record(.setupCenterDismissed, outcome: "home_card") }
                } label: {
                    Image(systemName: "xmark")
                        .lifeboardFont(.meta)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
                .accessibilityIdentifier("home.setupCenter.dismiss")
            }
            .padding(SwiftUITokens.spacing.s12)
            .lifeBoardWidgetGlass(cornerRadius: Radius.card, homeTile: true)
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.setupCenter.card")
            .task {
                settingsViewModel.reload()
                providerPreference = EvaProviderRouter.Preference.resolvedStoredPreference()
                await healthStore.bootstrap()
                _ = await evaAccess.hydrate()
            }
            .onReceive(NotificationCenter.default.publisher(for: SetupCenterHomeCardPreference.didChange)) { _ in
                isDismissed = SetupCenterHomeCardPreference.isDismissed
            }
        }
        }
        .onReceive(NotificationCenter.default.publisher(for: ConnectionResumeStore.didChange)) { _ in
            interrupted = ConnectionResumeStore.pending
            hasOptionalJourneyToResume = AppOnboardingStateStore.shared.load().hasOptionalJourneyToResume
        }
    }
}
