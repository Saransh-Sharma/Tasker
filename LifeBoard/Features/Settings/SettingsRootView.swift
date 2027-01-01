import SwiftUI

/// The default wide preview does not count as a visit. Only a category the
/// person picked should take over the screen when the sidebar disappears.
struct SettingsBrowserState {
    var query = ""
    var selection: SettingsDetailRoute?

    struct Panes {
        let sidebarWidth: CGFloat?
        let detail: SettingsDetailRoute?
    }

    func panes(for layout: LayoutClass, accessibilitySize: Bool) -> Panes {
        guard !accessibilitySize, layout == .padRegular || layout == .padExpanded else {
            return Panes(sidebarWidth: nil, detail: selection)
        }
        return Panes(sidebarWidth: layout == .padExpanded ? 390 : 320, detail: selection ?? .eva)
    }
}

/// Settings, in two levels: nine rows, each opening one page.
///
/// With a `destination` it shows that page alone; without one it shows the
/// rows, beside the chosen page where the window has room for both.
struct SettingsRootView: View {
    @ObservedObject var viewModel: SettingsViewModel
    let destination: SettingsDetailRoute?
    let presentationPreferences: PresentationPreferences?
    let onNavigate: ((SettingsDetailRoute) -> Void)?
    @Environment(\.lifeboardTokens) private var tokens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lifeboardLayoutClass) private var layoutClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var browser = SettingsBrowserState()
    @State private var healthStore = HealthCoordinator.shared.connectionStore
    @State private var evaAccount = EvaCloudAccountState.shared
    @State private var journalIsLocked = false
    @AppStorage("eva.provider.preference.v1") private var evaPreference = EvaProviderRouter.Preference.cloud.rawValue
    @AppStorage("healthPrivacyLocalOnlyNoticeAcknowledged") private var didAcknowledgeHealthPrivacyNotice = false
    @AppStorage(ProductTelemetry.enabledKey) private var productTelemetryEnabled = true
    #if targetEnvironment(macCatalyst)
    @AppStorage("LifeBoard.mac.showMenuBar") private var showMenuBar = true
    #endif
    @State private var showsHealthPrivacyNotice = false
    /// The row a search just opened, marked for a moment.
    @State private var markedRow: String?
    /// Resolved on appear rather than recomputed per render: opening a SQLite
    /// index is not something a view body should do on every layout pass.
    @State private var recoveryStatus = RecoveryStatusService.live().status()
    init(
        viewModel: SettingsViewModel,
        destination: SettingsDetailRoute? = nil,
        presentationPreferences: PresentationPreferences? = nil,
        onNavigate: ((SettingsDetailRoute) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.destination = destination
        self.presentationPreferences = presentationPreferences
        self.onNavigate = onNavigate
    }

    private var spacing: SemanticSpacingTokens {
        tokens.spacing
    }
    /// A deliberate tail below the last setting.
    ///
    /// This used to be a hard-coded 172 on phone, chosen to clear the floating
    /// dock and composer. The shell already measures that chrome and reserves it
    /// as a bottom safe-area inset for every destination
    /// (`FoundationShell.reservedChromeHeight`), so the constant reserved it a
    /// second time and left a dead band under the list that grew or shrank with
    /// nothing. What remains is breathing room, the same on both layouts.
    private var premiumBottomClearance: CGFloat {
        spacing.s32
    }

    var body: some View {
        experienceBody
            .task {
                // Reading both searches walks every entry and note, so only
                // the Recovery screen pays for it.
                guard V2FeatureFlags.lifeBoardTrustClosureV1Enabled, destination == .recovery else { return }
                recoveryStatus = await SearchRecovery.status()
            }
            .onAppear(perform: refresh)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { viewModel.refreshPermissionStatus() }
            }
            .accessibilityIdentifier("settings.root")
            .alert("Health data stays on this device", isPresented: $showsHealthPrivacyNotice) {
                Button("Got it") {
                    didAcknowledgeHealthPrivacyNotice = true
                }
            } message: {
                Text("Health, mood and water logs aren’t synced to iCloud or analytics.")
            }
    }

    private func refresh() {
        viewModel.reload()
        refreshJournalLock()
        // "Now stays on this device" is news only to someone whose
        // data moved; a new install never had it anywhere else.
        showsHealthPrivacyNotice = V2FeatureFlags.healthIntegrationsV1Enabled
            && UserDefaults.standard.bool(forKey: "healthPrivacyMigrationAffectedUser")
            && didAcknowledgeHealthPrivacyNotice == false
        Task { await healthStore.refreshAuthorization() }
    }

    private func refreshJournalLock() {
        journalIsLocked = JournalPrivacyPolicyPersistence
            .load(from: JournalPrivacyPolicyPersistence.sharedDefaults)
            .requiresAuthentication
    }

    @ViewBuilder
    private var experienceBody: some View {
        if V2FeatureFlags.lifeBoardPremiumIAV5Enabled {
            if let destination {
                premiumDestination(destination)
            } else {
                premiumHub
            }
        } else {
            legacyExperience
        }
    }

    // MARK: First level

    private var premiumHub: some View {
        let panes = browser.panes(for: layoutClass, accessibilitySize: dynamicTypeSize.isAccessibilitySize)
        let split = panes.sidebarWidth != nil
        return ScreenScaffold(mode: .utility, placement: .focusedPresentation, readableWidth: split ? 1180 : 720) {
            HStack(spacing: 0) {
                if split || panes.detail == nil {
                    ScrollView {
                        SettingsHubList(
                            facts: facts,
                            selectedRoute: panes.detail,
                            onNavigate: split ? selectPadCategory : navigate,
                            query: $browser.query
                        )
                        .padding(.horizontal, split ? spacing.s20 : spacing.screenHorizontal)
                        .padding(.top, split ? spacing.s20 : spacing.s12)
                        .padding(.bottom, premiumBottomClearance)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .frame(width: panes.sidebarWidth)
                }
                if split { Divider().overlay(Color.lifeboard(.borderSubtle)) }

                // Keep the same page and scroll position while resizing. A
                // compact launch still opens categories on the native stack.
                if let route = panes.detail {
                    VStack(alignment: .leading, spacing: 0) {
                        if !split {
                            Button {
                                browser.selection = nil
                            } label: {
                                Label("All settings", systemImage: "chevron.backward")
                                    .frame(minHeight: 44)
                            }
                            .padding(.horizontal, spacing.screenHorizontal)
                            .accessibilityIdentifier("settings.showCategories")
                        }
                        premiumCategoryScroll(route)
                            .id(route)
                            .transition(.opacity)
                    }
                }
            }
            .animation(
                LifeBoardAnimation.animationsDisabled(reduceMotion: reduceMotion) ? nil : LifeBoardAnimation.roleLocalState,
                value: browser.selection
            )
        }
    }

    /// One fact per row id: the nine rows, then the rows search can find.
    private var facts: [String: String] {
        var facts = SettingsFacts.rows(
            for: viewModel,
            journalIsLocked: journalIsLocked,
            sharesUsageData: productTelemetryEnabled
        )
        for route in SettingsDetailRoute.categories {
            facts["settings.category.\(route.rawValue)"] = fact(for: route)
        }
        facts["settings.eva.runsOn"] = facts["settings.category.\(SettingsDetailRoute.eva.rawValue)"]
        facts["settings.health.sync"] = facts["settings.category.\(SettingsDetailRoute.health.rawValue)"]
        facts["settings.appearance.atmosphere.preview"] = presentationPreferences?.daypartSelection.title
        #if targetEnvironment(macCatalyst)
        facts["settings.appearance.menuBar.toggle"] = showMenuBar ? String(localized: "On") : String(localized: "Off")
        #endif
        return facts
    }

    private func fact(for route: SettingsDetailRoute) -> String? {
        switch route {
        case .eva:
            SettingsFacts.eva(
                runsOffline: evaPreference == EvaProviderRouter.Preference.offline.rawValue,
                isConnected: evaAccount.isAuthenticated,
                answersLeft: evaAccount.quota?.remaining,
                device: DeviceNoun.current
            )
        case .reminders:
            viewModel.notificationStatusLabel
        case .calendar:
            viewModel.calendarStatusSummary
        case .health:
            SettingsFacts.health(lastSync: healthStore.lastSuccessfulSync, isRefreshing: healthStore.isRefreshing)
        case .planAndOrganize:
            SettingsFacts.planAndAreas(weekStartsOn: viewModel.weekStartsOnSummary)
        case .lookAndFeel:
            presentationPreferences?.daypartSelection.title
        case .privacyAndData:
            SettingsFacts.privacy(journalIsLocked: journalIsLocked)
        case .help:
            "v\(viewModel.appVersion)"
        case .advanced:
            SettingsFacts.advanced(
                rowCount: SettingsRowCatalog.rows(on: .advanced).count,
                recovery: recoveryStatus.worstHealth
            )
        default:
            nil
        }
    }

    // MARK: Second level

    @ViewBuilder
    private func premiumDestination(_ route: SettingsDetailRoute) -> some View {
        switch route {
        case .setupCenter:
            SetupCenterView(settingsViewModel: viewModel, onNavigate: navigate)
        case .llm:
            LLMSettingsView(currentThread: .constant(nil))
                .environmentObject(viewModel.assistantAppManager)
                .environment(LLMRuntimeCoordinator.shared.evaluator)
        case .chats:
            ChatsSettingsView(currentThread: .constant(nil))
                .environmentObject(viewModel.assistantAppManager)
                .environment(LLMRuntimeCoordinator.shared.evaluator)
        case .models:
            ModelsSettingsView()
                .environmentObject(viewModel.assistantAppManager)
                .environment(LLMRuntimeCoordinator.shared.evaluator)
        case .evaCloud:
            EvaCloudSettingsView()
        case .evaMemory:
            LLMPersonalMemorySettingsView()
        case .evaChatData:
            LLMDataPrivacySettingsView(currentThread: .constant(nil))
        case .instructions:
            SettingsInstructionsPage(appManager: viewModel.assistantAppManager)
        case .recovery:
            RecoveryCenterView(
                status: recoveryStatus,
                onRebuilt: { recoveryStatus = await SearchRecovery.status() },
                onExportDiagnostics: viewModel.copyRecoveryDiagnostics
            )
        case .notices:
            CreditsView()
        case .lifeManagement:
            StatusSurface(
                state: .unavailable,
                title: "Life management",
                message: "Go back and open it again."
            )
        default:
            premiumCategoryScroll(route)
        }
    }

    /// Beside the list the bar says "Settings", so the page names itself. On
    /// its own the bar already does.
    private func premiumCategoryScroll(_ route: SettingsDetailRoute) -> some View {
        let isBesideList = destination == nil
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if isBesideList {
                        SettingsCategoryHeading(route: route)
                            .padding(.horizontal, spacing.screenHorizontal)
                            .padding(.top, spacing.s16)
                    }
                    page(route)
                    if route == .help || route == .dataAndHelp { SettingsFooterView() }
                }
                .containerRelativeFrame(.horizontal)
                .padding(.bottom, premiumBottomClearance)
                .environment(\.markedSettingsRow, markedRow)
            }
            .task(id: SettingsRowReveal.shared.requestID) { await revealRequestedRow(on: route, in: proxy) }
        }
        .scrollIndicators(.hidden)
        .navigationTitle(isBesideList ? "Settings" : route.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Goes to the row a search result stands for and marks it briefly. A page
    /// opened any other way has none, so it opens at the top.
    private func revealRequestedRow(on route: SettingsDetailRoute, in proxy: ScrollViewProxy) async {
        guard let row = SettingsRowReveal.shared.take(on: route) else { return }
        // The page is still being laid out and pushed.
        try? await Task.sleep(for: .milliseconds(350))
        withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)) {
            proxy.scrollTo(row, anchor: .center)
        }
        markedRow = row
        try? await Task.sleep(for: .seconds(2))
        if markedRow == row { markedRow = nil }
    }

    @ViewBuilder
    private func page(_ route: SettingsDetailRoute) -> some View {
        switch route {
        case .eva:
            SettingsEvaPage(viewModel: viewModel, onNavigate: navigate)
        case .reminders:
            SettingsNotificationsPage(viewModel: viewModel)
        case .calendar:
            SettingsCalendarPage(viewModel: viewModel)
        case .health:
            SettingsHealthPage()
        case .calendarAndHealth:
            SettingsCalendarPage(viewModel: viewModel)
            SettingsHealthPage()
        case .planAndOrganize:
            SettingsPlanPage(viewModel: viewModel, onNavigate: navigate)
        case .lookAndFeel:
            lookAndFeelPage
        case .privacyAndData:
            privacyPage
        case .help:
            SettingsHelpPage(viewModel: viewModel, onNavigate: navigate)
        case .dataAndHelp:
            privacyPage
            SettingsHelpPage(viewModel: viewModel, onNavigate: navigate)
        case .advanced:
            SettingsAdvancedPage(
                viewModel: viewModel,
                recovery: recoveryStatus.worstHealth,
                onNavigate: navigate
            )
        default:
            EmptyView()
        }
    }

    private var privacyPage: some View {
        SettingsPrivacyPage(
            journalIsLocked: journalIsLocked,
            onNavigate: navigate,
            onJournalPrivacyClosed: refreshJournalLock
        )
    }

    @ViewBuilder
    private var lookAndFeelPage: some View {
        #if targetEnvironment(macCatalyst)
        SettingsPageStack {
            SettingsCard {
                SettingsToggleRow(
                    iconName: "menubar.rectangle",
                    title: String(localized: "Show LifeBoard in the menu bar"),
                    subtitle: String(localized: "Add a task or check today’s plan while LifeBoard is running."),
                    isOn: $showMenuBar,
                    accessibilityIdentifier: "settings.appearance.menuBar.toggle"
                )
            }
            .settingsRowTarget("settings.appearance.menuBar.toggle")
        }
        #endif
        let shimmer = Binding(
            get: { viewModel.decorativeButtonEffectsEnabled },
            set: { viewModel.setDecorativeButtonEffectsEnabled($0) }
        )
        if let presentationPreferences {
            SettingsLookAndFeelView(preferences: presentationPreferences, decorativeEffectsEnabled: shimmer)
                .padding(.horizontal, spacing.screenHorizontal)
                .padding(.top, spacing.s16)
        } else {
            SettingsPageStack {
                SettingsCard {
                    SettingsToggleRow(
                        iconName: "sparkles",
                        title: "Button shimmer",
                        subtitle: nil,
                        isOn: shimmer,
                        accessibilityIdentifier: "settings.appearance.decorativeButtonEffects.toggle"
                    )
                }
                .accessibilityIdentifier("settings.appearance.decorativeButtonEffects.card")
            }
        }
    }

    // MARK: Without the two levels

    /// The rollback layout: every page on one scroll, in the same order.
    private var legacyExperience: some View {
        ScreenScaffold(mode: .utility, placement: .focusedPresentation, readableWidth: 720) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(SettingsDetailRoute.categories) { route in
                        SettingsSectionHeader(title: route.title)
                            .padding(.top, SettingsMetrics.sectionSpacing)
                        page(route)
                    }
                    SettingsFooterView()
                }
                .padding(.bottom, spacing.s24)
            }
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: Navigation

    /// Opens a page beside the list; anything deeper is pushed.
    private func selectPadCategory(_ route: SettingsDetailRoute) {
        if route.isCategory {
            browser.selection = route
        } else {
            navigate(route)
        }
    }

    private func navigate(_ route: SettingsDetailRoute) {
        if let onNavigate {
            onNavigate(route)
            return
        }
        switch route {
        case .lifeManagement:
            viewModel.onNavigateToLifeManagement?()
        case .llm:
            viewModel.onNavigateToAISettings?()
        case .chats:
            viewModel.onNavigateToChats?()
        case .models:
            viewModel.onNavigateToModels?()
        default:
            break
        }
    }
}
