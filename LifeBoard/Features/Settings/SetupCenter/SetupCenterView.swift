import SwiftUI
import UIKit

struct SetupCenterView: View {
    @ObservedObject var settingsViewModel: SettingsViewModel
    @ObservedObject private var appManager: AppManager
    let onNavigate: (SettingsDetailRoute) -> Void
    let context: ConnectionPresentationContext?

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var healthStore = HealthCoordinator.shared.connectionStore
    @StateObject private var evaAccess = EvaCloudAccessCoordinator.shared
    @State private var choseSection = false
    @State private var expandedIntegration: SetupCenterIntegration?
    @State private var scrollTarget: String?
    @State private var showsHealthPrompt = false
    @State private var showsHealthAccess = false
    @State private var showsHealthWriteBack = false
    @State private var showsCalendarChooser = false
    @State var showsEvaConsent = false
    @State private var providerPreference = EvaProviderRouter.Preference.resolvedStoredPreference()

    init(
        settingsViewModel: SettingsViewModel,
        onNavigate: @escaping (SettingsDetailRoute) -> Void,
        context: ConnectionPresentationContext? = nil
    ) {
        let resumed = ConnectionResumeStore.pending.sorted { $0.rawValue < $1.rawValue }.first
        let resolved = context ?? resumed.map { ConnectionPresentationContext($0, from: .home, returningTo: .settings) }
        self.context = resolved
        _expandedIntegration = State(initialValue: resolved?.integration)
        _scrollTarget = State(initialValue: resolved?.integration.rawValue)
        self.settingsViewModel = settingsViewModel
        _appManager = ObservedObject(wrappedValue: settingsViewModel.assistantAppManager)
        self.onNavigate = onNavigate
    }

    private var offlineModelReady: Bool {
        guard let current = appManager.currentModelName else { return false }
        return appManager.installedModels.contains(current)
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
            healthHasObservableData: !healthStore.aggregates.isEmpty,
            healthIsRefreshing: healthStore.isRefreshing,
            healthErrorCode: healthStore.nonSensitiveErrorCode,
            healthPresentation: healthStore.presentation,
            evaAccessState: evaAccess.state,
            evaUsesOfflineProvider: providerPreference == .offline,
            offlineModelReady: offlineModelReady
        )
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Connections")
                        .lifeboardFont(.screenTitle)
                        .foregroundStyle(Color.lifeboard(.textPrimary))
                    Text("All optional. Change them any time.")
                        .lifeboardFont(.support)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                    Text(status.summary)
                        .lifeboardFont(.meta)
                        .foregroundStyle(Color.lifeboard(.textTertiary))
                        .padding(.top, 4)
                        .accessibilityIdentifier("setupCenter.summary")
                }
                .padding(.bottom, 4)

                calendarCard(status.calendar).id(SetupCenterIntegration.calendar.rawValue)
                healthCard(status.health).id(SetupCenterIntegration.health.rawValue)
                evaCard(status.eva).id(SetupCenterIntegration.eva.rawValue)
                }
                .scrollTargetLayout()
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .onChange(of: scrollTarget) { _, target in
                guard let target else { return }
                withAnimation(MotionProfile.route.animation(reduceMotion: reduceMotion)) {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
        }
        .navigationTitle("Connections")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("setupCenter.root")
        .task { await refreshAll(selectRecommended: true) }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await ProductTelemetry.shared.record(.connectorResult, outcome: "settings_recovery_return")
                await refreshAll(selectRecommended: false)
            }
        }
        .onChange(of: status) { previous, current in
            let completed = previous.snapshots.first { $0.integration == expandedIntegration }?.state.isReady == false
                && current.snapshots.first { $0.integration == expandedIntegration }?.state.isReady == true
            guard completed else { return }
            UIAccessibility.post(notification: .announcement, argument: String(localized: "Connected"))

        }
        .sheet(isPresented: $showsHealthPrompt) {
            HealthConnectionSheet(context: context ?? .init(.health, from: .settings))
        }
        .sheet(isPresented: $showsHealthAccess) { HealthAccessInstructions() }
        .sheet(isPresented: $showsEvaConsent) {
            EvaCloudConsentSheet(access: evaAccess, source: .setupCenter, identifierPrefix: "setupCenter.eva.consent") { succeeded in
                Task { await ProductTelemetry.shared.record(.connectorResult, outcome: succeeded ? "eva_cloud_completed" : "eva_cloud_failed") }
            }
        }
        .sheet(isPresented: $showsHealthWriteBack) {
            HealthConnectPromptSheet(
                leadDomain: .activity,
                initialWritableDomains: Set(healthStore.statuses.values.filter(\.writeEnabled).map(\.domain)),
                requestsWriteBack: true,
                onConnect: { domains in
                    showsHealthWriteBack = false
                    Task {
                        if !domains.isEmpty { await healthStore.requestWriteBack(domains: domains) }
                        for domain in HealthDomain.allCases where domain.supportsWriteBack && !domains.contains(domain) {
                            await healthStore.setWriteEnabled(false, for: domain)
                        }
                    }
                },
                onDecline: { showsHealthWriteBack = false }
            )
        }

        .sheet(isPresented: $showsCalendarChooser) {
            EventKitCalendarChooserContainerView(
                service: settingsViewModel.calendarService,
                initialSelectedCalendarIDs: settingsViewModel.selectedCalendarIDs,
                requiresAtLeastOneSelection: true,
                onCancel: {
                    Task { await ProductTelemetry.shared.record(.connectorResult, outcome: "calendar_chooser_cancelled") }
                },
                onCommit: settingsViewModel.updateSelectedCalendarIDs
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }
}

private extension SetupCenterView {
    func calendarCard(_ snapshot: SetupCenterIntegrationSnapshot) -> some View {
        SetupCenterDisclosureCard(snapshot: snapshot, isExpanded: expandedIntegration == .calendar, onToggle: { toggle(.calendar) }) {
            VStack(alignment: .leading, spacing: 14) {
                explanation(snapshot)
                SetupCenterPrimaryAction(
                    title: snapshot.recoveryAction.isEmpty ? String(localized: "Loading…") : snapshot.recoveryAction,
                    identifier: "setupCenter.calendar.action",
                    isEnabled: snapshot.state != .checking,
                    action: { handleCalendarAction(snapshot.recoveryActionKind) }
                )
                .id("calendar.action")
            }
        }
    }

    func healthCard(_ snapshot: SetupCenterIntegrationSnapshot) -> some View {
        SetupCenterDisclosureCard(snapshot: snapshot, isExpanded: expandedIntegration == .health, onToggle: { toggle(.health) }) {
            VStack(alignment: .leading, spacing: 14) {
                explanation(snapshot)
                Text("Eva may use Health data. Change this in Eva settings.")
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                if healthStore.isRefreshing {
                    ProgressView("Syncing…")
                        .accessibilityIdentifier("setupCenter.health.loading")
                } else {
                    if !snapshot.recoveryAction.isEmpty {
                    SetupCenterPrimaryAction(title: snapshot.recoveryAction, identifier: "setupCenter.health.action") {
                        handleHealthAction(snapshot.recoveryActionKind)
                    }
                    .id("health.action")
                    }
                    Button("Save to Health") { showsHealthWriteBack = true }
                        .buttonStyle(.lifeBoardChip)
                    if HealthAuthorizationPromptState.hasRequested {
                        Button("Manage Health access") { showsHealthAccess = true }
                            .buttonStyle(.lifeBoardChip)
                            .accessibilityIdentifier("setupCenter.health.settings")
                    }
                }
            }
        }
    }

    func evaCard(_ snapshot: SetupCenterIntegrationSnapshot) -> some View {
        SetupCenterDisclosureCard(snapshot: snapshot, isExpanded: expandedIntegration == .eva, onToggle: { toggle(.eva) }) {
            VStack(alignment: .leading, spacing: 14) {
                explanation(snapshot)
                if evaAccess.isWorking && providerPreference == .cloud {
                    ProgressView(evaAccess.account.activationStage.progressCaption ?? String(localized: "Connecting…"))
                        .accessibilityIdentifier("setupCenter.eva.loading")
                } else {
                    evaPrimaryAction(snapshot)
                        .id("eva.action")
                }
                if let error = SetupCenterStatus.secondaryEvaErrorMessage(
                    evaAccess.errorMessage,
                    explanation: snapshot.explanation
                ) {
                    Text(error)
                        .lifeboardFont(.caption1)
                        .foregroundStyle(Color.lifeboard(.statusWarning))
                        .accessibilityIdentifier("setupCenter.eva.error")
                }
                evaAlternativeActions
            }
        }
    }

    func explanation(_ snapshot: SetupCenterIntegrationSnapshot) -> some View {
        Text(snapshot.explanation)
            .lifeboardFont(.support)
            .foregroundStyle(Color.lifeboard(.textSecondary))
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    func evaPrimaryAction(_ snapshot: SetupCenterIntegrationSnapshot) -> some View {
        if providerPreference == .offline {
            SetupCenterPrimaryAction(title: offlineModelReady ? String(localized: "Eva settings") : String(localized: "Choose a model"), identifier: "setupCenter.eva.offline") {
                onNavigate(.llm)
            }
        } else {
            switch evaAccess.state {
            case .needsActivation:
                SetupCenterPrimaryAction(title: String(localized: "Turn on Eva"), identifier: "setupCenter.eva.activate", action: activateCloudEva)
            case .temporarilyUnavailable:
                SetupCenterPrimaryAction(title: String(localized: "Try again"), identifier: "setupCenter.eva.retry", action: retryCloudEva)
            case .appleReauthenticationRequired:
                SetupCenterPrimaryAction(title: String(localized: "Reconnect with Apple"), identifier: "setupCenter.eva.reconnectApple", action: reconnectAppleEva)
            case .quotaExhausted:
                SetupCenterPrimaryAction(title: String(localized: "Use \(DeviceNoun.this)"), identifier: "setupCenter.eva.offline", action: chooseOfflineEva)
            case .ready:
                SetupCenterPrimaryAction(title: String(localized: "Eva settings"), identifier: "setupCenter.eva.manage") { onNavigate(.llm) }
            case .hydrating, .activating:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    var evaAlternativeActions: some View {
        if providerPreference == .cloud {
            Button(String(localized: "Use \(DeviceNoun.this)"), action: chooseOfflineEva)
                .buttonStyle(.lifeBoardChip)
                .accessibilityIdentifier("setupCenter.eva.provider.offline")
            if evaAccess.state == .needsActivation {
                Button("Not now") {
                    choseSection = true
                    expandedIntegration = nil
                    ConnectionResumeStore.setPending(.eva, false)
                }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("setupCenter.eva.notNow")
            }
        } else {
            Button("Use the cloud") {
                providerPreference = .cloud
                activateCloudEva()
            }
            .buttonStyle(.lifeBoardChip)
            .accessibilityIdentifier("setupCenter.eva.provider.cloud")
        }
    }

    func toggle(_ integration: SetupCenterIntegration) {
        choseSection = true
        withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)) {
            expandedIntegration = expandedIntegration == integration ? nil : integration
            if expandedIntegration != nil {
                scrollTarget = integration.rawValue
                Task { @MainActor in
                    await Task.yield()
                    await Task.yield()
                    guard expandedIntegration == integration else { return }
                    scrollTarget = "\(integration.rawValue).action"
                }
            }
        }
    }

    func handleCalendarAction(_ action: SetupCenterRecoveryAction) {
        Task { await ProductTelemetry.shared.record(.connectorResult, outcome: "calendar_started") }
        switch action {
        case .chooseCalendars:
            settingsViewModel.calendarService.refreshContext(reason: "setup_center_chooser_requested")
            showsCalendarChooser = true
        case .refreshCalendars:
            settingsViewModel.calendarService.refreshAuthorizationStatus()
            settingsViewModel.calendarService.refreshContext(reason: "setup_center_retry")
        case .openSystemSettings:
            openSystemSettings()
        case .requestCalendarAccess:
            settingsViewModel.requestCalendarPermission { granted in
                Task { await ProductTelemetry.shared.record(.connectorResult, outcome: granted ? "calendar_permission_completed" : "calendar_permission_failed") }
                guard granted else { return }
                settingsViewModel.calendarService.refreshContext(reason: "setup_center_permission_granted")
                showsCalendarChooser = true
            }
        case .none, .requestHealthAccess, .syncHealth, .manageHealthAccess:
            break
        }
    }

    func handleHealthAction(_ action: SetupCenterRecoveryAction) {
        switch action {
        case .manageHealthAccess: showsHealthAccess = true
        case .requestHealthAccess:
            showsHealthPrompt = true
        case .syncHealth:
            Task {
                await ProductTelemetry.shared.record(.connectorResult, outcome: "health_sync_retry_started")
                await healthStore.syncNow()
                await ProductTelemetry.shared.record(
                    .connectorResult,
                    outcome: healthStore.nonSensitiveErrorCode == nil ? "health_sync_retry_completed" : "health_sync_retry_failed",
                    errorCode: healthStore.nonSensitiveErrorCode
                )
            }
        case .openSystemSettings:
            openSystemSettings()
        case .none, .requestCalendarAccess, .chooseCalendars, .refreshCalendars:
            break
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func activateCloudEva() {
        // The first connection is the consent step; after that, connecting
        // again needs no second confirmation.
        guard evaAccess.hasConfirmedCloudConsent else {
            Task { await ProductTelemetry.shared.record(.connectorResult, outcome: "eva_cloud_started") }
            showsEvaConsent = true
            return
        }
        evaAccess.selectCloud()
        Task {
            await ProductTelemetry.shared.record(.connectorResult, outcome: "eva_cloud_started")
            let succeeded = await evaAccess.ensureActivated(source: .setupCenter)
            await ProductTelemetry.shared.record(.connectorResult, outcome: succeeded ? "eva_cloud_completed" : "eva_cloud_failed")
        }
    }
    func retryCloudEva() {
        evaAccess.selectCloud()
        Task { _ = await evaAccess.ensureActivated(source: .setupCenter) }
    }
    func reconnectAppleEva() { Task { _ = await evaAccess.reconnectApple() } }
    func chooseOfflineEva() {
        evaAccess.selectOffline()
        providerPreference = .offline
        if !offlineModelReady { onNavigate(.llm) }
    }

    var grantBindings: [(grant: EvaConsentPolicy.Grant, title: String, isOn: Binding<Bool>)] {
        EvaConsentPolicy.Grant.selectable.map { grant in
            (grant, grantTitle(grant), Binding(
                get: { evaAccess.selectedGrants.contains(grant) },
                set: { enabled in
                    if enabled { evaAccess.selectedGrants.insert(grant) }
                    else { evaAccess.selectedGrants.remove(grant) }
                }
            ))
        }
    }
    func grantTitle(_ grant: EvaConsentPolicy.Grant) -> String {
        grant.onboardingTitle
    }

    func refreshAll(selectRecommended: Bool) async {
        settingsViewModel.calendarService.refreshAuthorizationStatus()
        if settingsViewModel.calendarService.snapshot.authorizationStatus.isAuthorizedForRead {
            settingsViewModel.calendarService.refreshContext(reason: "setup_center_refresh")
        }
        settingsViewModel.reload()
        providerPreference = EvaProviderRouter.Preference.resolvedStoredPreference()
        await healthStore.bootstrap()
        // Opening Settings is a status read. Only an explicit connection
        // action may create an assistant session or present consent.
        if selectRecommended && context == nil && !choseSection && expandedIntegration == nil {
            expandedIntegration = status.recommendedNextAction
            scrollTarget = status.recommendedNextAction?.rawValue
            if let recommendation = status.recommendedNextAction {
                Task { @MainActor in
                    await Task.yield()
                    await Task.yield()
                    guard expandedIntegration == recommendation else { return }
                scrollTarget = "\(recommendation.rawValue).action"
                }
            }
        }
        let resolved = status
        let outcome = resolved.snapshots
            .map { "\($0.integration.rawValue)_\(telemetryLabel($0.state))" }
            .joined(separator: "_")
        await ProductTelemetry.shared.record(.connectorResult, outcome: "final_state_\(outcome)")
        await ProductTelemetry.shared.record(.setupCenterOpened)
    }

    func telemetryLabel(_ state: SetupCenterConnectorState) -> String {
        switch state {
        case .notStarted: "not_started"
        case .actionRequired: "action_required"
        case .checking: "checking"
        case .waiting: "waiting"
        case .ready: "ready"
        case .limited: "limited"
        case .attention: "attention"
        }
    }
}
