import Combine
import Observation
import SwiftUI
import LifeBoardDomain
import UIKit

struct AdaptiveHome: View {
    @ObservedObject private var folio = FolioPins.shared
    @State private var editFolio = false
    @State private var editScope = "shared"
    @State private var lockedContext: String?
    @State private var showWidgets = false
    @State private var showLayouts = false
    @State private var folioBriefing = false
    #if DEBUG && targetEnvironment(simulator)
    @State private var previewContext: String?
    #endif
    let projectionAdapter: HomeProjectionCoordinator
    let preferences: PresentationPreferences
    let router: AppRouter
    let captureRouter: CaptureRouter
    let phaseIIRepository: (any PhaseIIRepository)?
    let hasPlanningRepository: Bool
    @Environment(\.finishedTaskReader) private var finishedTaskReader
    @State private var ritualRevision = 0
    let planningRepository: CoreDataPlanningRepository?
    let hasTrackFoundationRepository: Bool
    let onCustomizationChanged: (Bool) -> Void
    let contextProviderRegistry: HomeContextCandidateProviderRegistry
    @AppStorage(OnboardingFirstAction.key) private var firstActionReceipt = Data()
    var firstAction: OnboardingFirstAction? { .read(firstActionReceipt) }
    let gettingStarted: HomeGettingStartedCard?
    /// Resolves what each Home mode actually changes. Modes were persisted and
    /// restored but had no reachable control and no effect beyond Low Energy.
    let modePolicy: any DashboardModePolicy = DeterministicDashboardModePolicy()

    @State var store: AdaptiveHomeStore
    @State var lifeOSStore: HomeLifeOSProjectionStore
    @State var repairStore: PlanStore?
    @State var healthStore = HealthCoordinator.shared.connectionStore
    @State var selectedMood: JournalMood = .none
    @State var moodEnergy: Int?
    @State var showsMoodDial = false
    @State var captureOrbState = CaptureOrbPresentationState()
    @State var contextReasonCandidate: HomeContextCandidate?
    @State var expandedTaskWidgetIDs: Set<UUID> = []
    @State var showsFastingError = false
    @State var showsFastEndReceipt = false
    @State var fastStartReceiptAt: Date?
    @State var contextSuppressionReceipt: ActionReceiptPresentation?
    @State var suppressedContext: HomeContextCandidate?
    @State var fastingStateChangeTrigger = 0
    @State var refreshCoordinator = AdaptiveHomeRefreshCoordinator()
    @State var renderPlanCache = HomeDashboardRenderPlanCache()
    @State var presentedRenderPlan = HomeDashboardRenderPlan.empty
    @State var isScrolling = false
    /// Drives the one-shot daypart cross-dissolve. Incremented on a real
    /// daypart boundary or a manual override, never on a redraw.
    @State var daypartTransitionTrigger = 0
    /// Bumped when the evening ritual is snoozed, so the entry row re-evaluates
    /// without waiting for the next Home reload.
    @State var dayRitualSnoozeGeneration = 0
    @State var stacks = HomeCardStacks()
    @State var homeScroll = ScrollPosition()
    /// Bumped when the clock alone changes what "Now" is.
    @State var nowRevision = 0
    /// True while the repair body is showing its applied receipt. The stage
    /// resolver would otherwise drop to `.act` the moment the drift is gone and
    /// unmount the body — taking the receipt and its Undo with it.
    @State var repairReceiptIsShowing = false
    /// Whether today is started and closed, from its applied receipts. `isClosed`
    /// drives `.rest`; `isOpened` stops the morning re-offering a commitment.
    @State private var loadedDayMarks: HomeDayMarks?
    var dayMarks: HomeDayMarks { loadedDayMarks ?? HomeDayMarks() }
    /// The loop's own continuity, read from applied receipts.
    @State var dayLoopSummary: DayLoopSummary?
    /// In-app Home is already behind the device unlock, so a glanceable card
    /// shows its real value here by default. Redaction is for surfaces that
    /// render outside the unlocked app — widgets, Spotlight, notification
    /// previews — and for Work mode, which is what gets screen-shared.
    @AppStorage("lifeOS.home.sensitive_cards.enabled") var permitsSensitiveHomeContent = true
    @AppStorage("lifeOS.home.dashboardDensity.v1") var dashboardDensity: DashboardDensity = .balanced
    @Environment(\.homeHabitsToday) var homeHabitsToday
    @State var showsWelcomeBack = false
    @Environment(\.homeFocusCapture) var homeFocusCapture
    @Environment(\.homeOpenOverdueRescue) var homeOpenOverdueRescue
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.accessibilityVoiceOverEnabled) var voiceOverEnabled
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.scenePhase) var scenePhase
    @Environment(\.lifeBoardAtmosphereSnapshot) var atmosphereSnapshot
    @Environment(\.lifeBoardAtmosphereIsHosted) var atmosphereIsHosted
    @Environment(\.lifeBoardRootActivity) var rootActivity

    init(
        projectionAdapter: HomeProjectionCoordinator,
        preferences: PresentationPreferences,
        router: AppRouter,
        captureRouter: CaptureRouter,
        repository: (any DashboardLayoutRepository)?,
        phaseIIRepository: (any PhaseIIRepository)? = nil,
        planningRepository: CoreDataPlanningRepository? = nil,
        trackFoundationRepository: CoreDataTrackFoundationRepository? = nil,
        goalSampleProvider: (any GoalSampleRepository)? = nil,
        wellnessRepository: (any WellnessRepository)? = nil,
        nutritionRepository: (any NutritionRepository)? = nil,
        lifeMomentRepository: (any LifeMomentRepository)? = nil,
        gettingStarted: HomeGettingStartedCard? = nil,
        onCustomizationChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.gettingStarted = gettingStarted
        self.projectionAdapter = projectionAdapter
        self.preferences = preferences
        self.router = router
        self.captureRouter = captureRouter
        self.phaseIIRepository = phaseIIRepository
        self.hasPlanningRepository = planningRepository != nil
        self.planningRepository = planningRepository
        self.hasTrackFoundationRepository = trackFoundationRepository != nil
        self.onCustomizationChanged = onCustomizationChanged
        self.contextProviderRegistry = HomeContextCandidateProviderRegistry.forHome(
            planningRepository: planningRepository,
            phaseIIRepository: phaseIIRepository,
            trackFoundationRepository: trackFoundationRepository,
            lifeMomentRepository: lifeMomentRepository
        )
        _repairStore = State(initialValue: planningRepository.map {
            PlanStore(planningRepository: $0, blockRepository: $0,
                scenarioCoordinator: DefaultPlanningScenarioCoordinator(planning: $0, mutations: $0))
        })
        _store = State(initialValue: AdaptiveHomeStore(repository: repository))
        _lifeOSStore = State(initialValue: HomeLifeOSProjectionStore(
            planningRepository: planningRepository,
            trackRepository: trackFoundationRepository,
            phaseIIRepository: phaseIIRepository,
            goalSampleProvider: goalSampleProvider,
            wellnessRepository: wellnessRepository,
            nutritionRepository: nutritionRepository,
            lifeMomentRepository: lifeMomentRepository,
            healthMetrics: HealthCoordinator.shared.metricsReader
        ))
    }

    private func folioContext(_ now:HomeNow?) -> String {
        #if DEBUG && targetEnvironment(simulator)
        if let previewContext { return previewContext }
        #endif
        if let session = lifeOSStore.activeFocusSession, session.state != .ended { return "H06" }
        let date = lifeOSStore.presentationDate
        let line = HomeHeaderLine(date:"",facts:lifeOSStore.dayFacts,now:date)
        if (line.over ?? 0) >= 1800 { return "H05" }
        if showsWelcomeBack { return "H07" }
        if gettingStarted != nil && firstActionReceipt.isEmpty && line.taskCount == 0 { return "H10" }
        let hour = Calendar.current.component(.hour,from:date)
        if hour >= 18 || hour < 4 { return "H09" }
        if let now, case .nothingPlanned = now.choice, lifeOSStore.isNothingPlannedToday(hasFinishedTasks: false) { return "H08" }
        return "H01"
    }

    private func folioWidgets(_ context:String) -> some View {
        FolioGrid(pins:folio,context:context,editing:$editFolio,scope:$editScope,gallery:$showWidgets,layouts:$showLayouts) { tile in
            switch tile.id {
            case "sidekick":
                if tile.form == "catch" { captureRouter.request(kind:.task,source:.shell) }
                else if tile.form == "brief" { folioBriefing = true }
                else if tile.form == "feeling" { showsMoodDial = true }
                else { router.activateRoot(.eva) }
            case "mood": showsMoodDial = true
            case "writing": router.activateRoot(.journal)
            case "sleep": router.openLeaf(.wellness(.sleep),in:.track)
            case "steps","distance","minutes": router.openLeaf(.wellness(.movement),in:.track)
            case "habits": router.openLeaf(.habitBoard,in:.track)
            case "routine": router.openLeaf(.routines(.library),in:.track)
            case "focus","tasks","meetings": router.openLeaf(.planDay,in:.plan)
            default: router.activateRoot(.track)
            }
        }
    }

    var body: some View {
        #if DEBUG
        let _ = ScenicPulse.bodyEvaluated("HomeBody")
        #endif
        @Bindable var store = store
        let daypart = atmosphereSnapshot.semanticDaypart
        let palette = DaypartTokens.functionalPalette(for: daypart, colorScheme: colorScheme)
        let ambientPalette = daypart == .night && horizontalSizeClass == .regular
            ? DaypartTokens.palette(for: daypart)
            : palette
        let renderPlan = presentedRenderPlan.displaying(tileDisplay)
        let stage = dayLoopStage
        let now = currentNow
        let activeContext = lockedContext ?? folioContext(now)
        let above = activeContext != "H06" && !folio.stackFirst(editFolio ? editScope : activeContext)
        let presentation = nowPresentation(for: now)
        let nowIsShown = presentation.isShown(at: stage)
        let nowCard = HomeNowCardContext(now: now, presentation: presentation, isShown: nowIsShown)
        let firstTaskIsShown = nowCard.taskID != nil && nowCard.taskID == firstAction?.taskID
        let leadsWithGettingStarted = !store.isCustomizing && !firstActionReceipt.isEmpty && !firstTaskIsShown
        let slots = HomeSlotContext(
            renderPlan: renderPlan, daypart: daypart, palette: palette, ambientPalette: ambientPalette,
            stage: stage, now: now, nowPresentation: presentation, nowCard: nowCard,
            nowEventID: nowIsShown ? now?.eventID : nil,
            builders: cardBuilders(daypart: daypart, palette: palette, now: now, nowCard: nowCard)
        )

        ZStack(alignment: .bottom) {
            if atmosphereIsHosted == false {
                ScenicBackdrop(
                    scene: .home,
                    daypart: daypart,
                    requestedTier: preferences.renderingTier,
                    comfortProfile: preferences.comfortProfile
                )
                // A static warm tooth so the large flat canvas areas read as
                // pressed paper. No time input — this must never animate, and
                // it drops out entirely under Increased Contrast.
                .lifeboardPaperGrain()
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if let errorMessage = store.errorMessage {
                        StatusSurface(
                            state: .stale,
                            title: String(localized: "Home layout"),
                            message: errorMessage,
                            actionTitle: String(localized: "Dismiss"),
                            action: { store.dismissError() }
                        )
                    }

                    // The minute clock and habit loader must stay mounted when empty.
                    // Only visible sections add space below the lead.
                    FolioHomeLayout(
                        regular: horizontalSizeClass == .regular,
                        editing: editFolio || store.isCustomizing,
                        voiceOver: voiceOverEnabled,
                        typeSize: dynamicTypeSize,
                        hasSignals: !folio.visible(activeContext).isEmpty,
                        signalsFirst: above
                    ) {
                        if !store.isCustomizing { HomeReviewedMoveReceipt(store: lifeOSStore) }
                        overrunSlot(slots)
                        if above && !store.isCustomizing {
                            folioWidgets(activeContext).layoutValue(key: HomeWidgetColumn.self, value: true)
                        }
                        leadSlot(slots, leadsWithGettingStarted: leadsWithGettingStarted)
                        if !above && !store.isCustomizing {
                            folioWidgets(activeContext).layoutValue(key: HomeWidgetColumn.self, value: true)
                        }
                        eventsSlot(slots)
                        tasksSlot(slots)
                        fromEarlierSlot(slots)
                        habitsSlot(slots)
                        // The active suggestion owns a session ticket. Keep its
                        // identity with the day as larger text reflows the list.
                        if canShowFeatureHint(slots) {
                            FeatureHintRow(location: .home)
                        }
                    }

                    suggestionsSlot(slots)
                    if !store.isCustomizing, firstActionReceipt.isEmpty { gettingStarted }
                    keepSteadySlot(slots)
                    legacyCloseLoopSlot(slots)
                    dashboardSlot(slots)
                }
                .frame(maxWidth: 1080)
                .padding(.horizontal, horizontalSizeClass == .regular ? 28 : 20)
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
                // Clears the floating composer + dock chrome. The shell's
                // atmosphere background ignores the safe area, so this root
                // pads explicitly rather than relying on inset propagation.
                .padding(.bottom, store.isCustomizing ? 16 : 150)
            }
            .sheet(item: $lifeOSStore.taskReview) { review in
                HomeTaskReviewSheet(store: lifeOSStore, review: review, router: router)
            }
            .sheet(isPresented:$folioBriefing) { BriefingCard(kind:activeContext == "H09" ? .night : .morning) }
            #if DEBUG && targetEnvironment(simulator)
            .onReceive(NotificationCenter.default.publisher(for:Notification.Name("FolioReviewContext"))) { message in
                guard ProcessInfo.processInfo.arguments.contains("-UI_TESTING"),
                      ProcessInfo.processInfo.arguments.contains("-DISABLE_CLOUD_SYNC"),
                      let key = message.object as? String else { return }
                showsMoodDial = key == "moodDial"
                editFolio = key == "widgetEdit"
                showLayouts = key == "layouts"
                showWidgets = showLayouts || key == "gallery"
                if let layout = FolioCatalog.presets.first(where: { $0.context == key || "preset-" + $0.id == key }) {
                    if key.hasPrefix("preset-") {
                        // Review individual templates without extra pins. Real installs are additive.
                        folio.reset(layout.context, geometryOnly: false)
                        for tile in folio.visible(layout.context) where !layout.tiles.contains(where: { $0.id == tile.id }) {
                            folio.remove(tile.id, in: layout.context)
                        }
                    }
                    previewContext = layout.context
                    folio.apply(layout,to:layout.context)
                    folio.dismiss()
                }
            }
            #endif
            .onChange(of:editFolio) { _,on in
                lockedContext = on ? activeContext : nil
                store.setContextFrozen(on, reason:"folio-edit")
                onCustomizationChanged(on)
            }
            .scrollIndicators(.hidden)
            .scrollPosition($homeScroll)
            .onScrollPhaseChange { _, phase in
                isScrolling = phase != .idle
                store.setContextFrozen(isScrolling, reason: "home-scroll")
                if isScrolling == false, contextRefreshIsDeferred == false {
                    store.applyPendingContext()
                }
            }
            .lifeBoardReportsComposerScroll()
            .accessibilityIdentifier("foundation.home.scroll")

        }
        // The screen changing time of day should feel like weather moving
        // across it, not like a palette swap.
        .lifeboardDaypartCrossDissolve(trigger: daypartTransitionTrigger, daypart: daypart)
        .safeAreaInset(edge: .bottom, spacing: 8) {
            if store.isCustomizing {
                HomeCustomizationActionBar(
                    store: store,
                    palette: palette,
                    motionAnimation: motionAnimation
                )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
            }
        }
        .foregroundStyle(palette.color(for: .foreground))
        .environment(\.homeDayProjection, projectionAdapter)
        .modifier(HomeHeaderFactsPublisher(lifeOSStore: lifeOSStore))
        .modifier(HomeTaskChangeFollower { rereadTasks() })
        .toolbar(.hidden, for: .navigationBar)
        .modifier(presentations(palette: palette))
        .modifier(lifecycle(daypart: daypart))
        .modifier(stackLifecycle(now: now))
    }
}

// MARK: - Helpers
//
// Same-file private extension: private members stay reachable, and the
// file-size gate measures this span separately from the struct above.

extension AdaptiveHome {
    /// See `HomeDashboardRenderPlanner`; rebuilt per use, it holds only references.
    var renderPlanner: HomeDashboardRenderPlanner {
        HomeDashboardRenderPlanner(
            store: store,
            modePolicy: modePolicy,
            dashboardDensity: dashboardDensity,
            usesAccessibilityLayout: dynamicTypeSize.isAccessibilitySize
        )
    }

    /// The "Now" region as a concrete struct so its `body` runs in its own
    /// frame rather than inline here.
    func nowSection(_ context: HomeSlotContext, showsHeading: Bool) -> AdaptiveHomeNowSection {
        AdaptiveHomeNowSection(
            lead: context.nowPresentation.lead,
            now: context.now,
            store: store,
            lifeOSStore: lifeOSStore,
            router: router,
            captureRouter: captureRouter,
            palette: context.palette,
            showsHeading: showsHeading,
            state: nowSectionState(context.nowPresentation),
            pager: nowPager(for: context.now),
            stacks: stacks,
            canAct: { id in currentNow?.pageID == id },
            contextReasonCandidate: $contextReasonCandidate,
            contextSuppressionReceipt: $contextSuppressionReceipt,
            suppressedContext: $suppressedContext
        )
    }

    /// Everything a placement section needs to build one card, captured once
    /// per `body` so the sections stay free of Home's own state.
    func cardBuilders(
        daypart: ResolvedDaypart, palette: DaypartPalette, now: HomeNow?, nowCard: HomeNowCardContext
    ) -> HomeDashboardCardBuilders {
        HomeDashboardCardBuilders(
            resolvedKind: { placement in renderPlanner.resolvedWidgetKind(for: placement, daypart: daypart) },
            effectivePreset: { renderPlanner.effectivePreset(for: $0) },
            layoutRevision: { placement, kind, preset in
                var revision = layoutRevision(for: placement, kind: kind, preset: preset)
                if kind == .tasks { revision.nowTaskID = nowCard.taskID }
                return revision
            },
            scrollEntranceIntensity: { placement in scrollEntranceIntensity(for: placement, daypart: daypart) },
            makeWidget: { placement, kind, preset in
                var widget = dashboardWidget(for: placement, kind: kind, preset: preset, daypart: daypart, palette: palette)
                widget.now = now
                widget.nowCard = nowCard
                return widget
            }
        )
    }

    func refreshContextSelection(
        now: Date = HomeReferenceClock.now,
        boundary: HomeContextRefreshBoundary = .explicitRefresh,
        immediate: Bool = false
    ) {
        refreshCoordinator.request(
            now: now,
            boundary: boundary,
            immediate: immediate,
            deferred: contextRefreshIsDeferred,
            operation: performContextRefresh
        )
    }

    var contextRefreshIsDeferred: Bool {
        rootActivity.performsContinuousWork == false
    }

    @MainActor
    func performContextRefresh(
        _ request: AdaptiveHomeRefreshCoordinator.Request,
        generation: Int
    ) async {
        await lifeOSStore.loadForHome(isCurrent: { refreshCoordinator.isCurrent(generation) })
        guard refreshCoordinator.isCurrent(generation) else { return }
        stacks.finishedRead()
        recommendIfVisible()
        let permitsSensitive = permitsSensitiveHomeContent && router.dashboardMode != .work
        let mode = router.dashboardMode
        // Always retain the newest candidate inputs. The context service owns
        // automatic structural deferral; idle applies these without another read.
        do {
            let current = currentNow
            // "Nothing planned" and "All done" are not steps to suggest.
            let local = current?.isNextStep == false ? [] : HomeContextCandidateDerivation.homeContextCandidates(
                lifeOSStore: lifeOSStore,
                hero: current?.hero,
                lowEnergy: mode == .lowEnergy,
                now: request.now
            )
            let domainCandidates = await contextProviderRegistry.candidates(
                context: .init(date: request.now, refreshBoundary: request.boundary)
            )
            // Work from earlier has one place on Home, its own counted row.
            .filter { $0.id.hasPrefix(PlanningHomeContextCandidateSource.earlierTasksIDPrefix) == false }
            guard refreshCoordinator.isCurrent(generation) else { return }
            let candidates = mode == .lowEnergy
                ? HomeContextCandidateDerivation.lowEnergyCandidates(from: local + domainCandidates, now: request.now)
                : local + domainCandidates
            store.refreshContext(
                candidates: candidates,
                permitsSensitiveHomeContent: permitsSensitive,
                now: request.now,
                force: request.urgency == .immediate
            )
        }
        guard refreshCoordinator.isCurrent(generation) else { return }
        await refreshCardSnapshots(now: request.now, generation: generation)
    }

    /// Resolves provider snapshots for every currently visible placement at
    /// its effective size, so glance/compact bodies read domain providers
    /// instead of canonical stores.
    func refreshCardSnapshots(now: Date = HomeReferenceClock.now, generation: Int? = nil) async {
        let daypart = atmosphereSnapshot.semanticDaypart
        let renderPlan = dashboardRenderPlan(daypart: daypart, now: now)
        var seen = Set<String>()
        var requests: [(kind: DashboardWidgetKind, size: HomeCardSize)] = []
        for placement in renderPlan.visible {
            let kind = renderPlan.resolvedKinds[placement.id]
                ?? renderPlanner.resolvedWidgetKind(for: placement, daypart: daypart, now: now)
            let size = renderPlan.effectivePresets[placement.id]
                ?? renderPlanner.effectivePreset(for: placement.semanticSize)
            let key = HomeLifeOSProjectionStore.cardSnapshotKey(kind, size)
            guard seen.insert(key).inserted else { continue }
            requests.append((kind, size))
        }
        await lifeOSStore.refreshCardSnapshots(
            requests: requests,
            permitsSensitive: permitsSensitiveHomeContent,
            at: now,
            isCurrent: { generation.map(refreshCoordinator.isCurrent) ?? true }
        )
    }

    /// Says how many things are actually asking for attention, which the user
    /// cannot count at a glance once the list is longer than one.
    func nowSectionState(_ nowPresentation: HomeNowPresentation) -> String? {
        let count = nowPresentation.suggestions.count
        guard count > 1 else { return nil }
        return String(localized: "\(count) suggestions")
    }

    var dashboardRenderPlanInput: HomeDashboardRenderPlanSignature {
        return HomeDashboardRenderPlanSignature(
            placements: store.activeLayout.placements,
            mode: router.dashboardMode,
            density: dashboardDensity,
            daypart: atmosphereSnapshot.semanticDaypart,
            calendarDay: Calendar.current.startOfDay(for: HomeReferenceClock.now),
            isRegular: horizontalSizeClass == .regular,
            usesAccessibilityLayout: dynamicTypeSize.isAccessibilitySize,
            loopSpineEnabled: V2FeatureFlags.homeLoopSpineV1Enabled,
            contextCandidates: [],
            candidateInputs: store.contextSelection.candidates,
            dynamicType: String(describing: dynamicTypeSize),
            locale: Locale.current.identifier,
            timeZone: TimeZone.current.identifier,
            permitsSensitive: permitsSensitiveHomeContent
        )
    }

    func dashboardRenderPlan(
        daypart: ResolvedDaypart,
        now: Date = HomeReferenceClock.now
    ) -> HomeDashboardRenderPlan {
        let mode = router.dashboardMode
        let signature = dashboardRenderPlanInput
        return renderPlanCache.resolve(signature: signature) {
            renderPlanner.buildDashboardRenderPlan(mode: mode, daypart: daypart, now: now)
        }
    }

    func layoutRevision(for placement: DashboardWidgetPlacementValue, kind: DashboardWidgetKind,
                                preset: WidgetSizePreset) -> DashboardLayoutRevision {
        var content = lifeOSStore.cardSnapshot(kind: kind, size: preset)
        content?.updatedAt = .distantPast
        return DashboardLayoutRevision(id: placement.id, expanded: expandedTaskWidgetIDs.contains(placement.id),
            shortcut: tileDisplay(placement, kind, preset) == .shortcut,
            content: content, dynamicType: String(describing: dynamicTypeSize), locale: Locale.current.identifier)
    }

    var motionAnimation: Animation? {
        // Calm keeps the quieter local-state curve; everything else reflows.
        preferences.comfortProfile == .calm
            ? MotionProfile.localState.animation(reduceMotion: reduceMotion)
            : MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)
    }

    func scrollEntranceIntensity(
        for placement: DashboardWidgetPlacementValue,
        daypart: ResolvedDaypart
    ) -> CGFloat {
        guard store.isCustomizing == false else { return 0 }
        let isExpandedTaskCard = renderPlanner.resolvedWidgetKind(for: placement, daypart: daypart) == .tasks
            && expandedTaskWidgetIDs.contains(placement.id)
        // Preserve registration while an expanded list spans several viewports.
        return isExpandedTaskCard ? 0 : 1
    }

    /// Builds one dashboard card. Deliberately returns the concrete
    /// `HomeDashboardWidget` rather than `some View`: the card's own `body`
    /// then runs in its own stack frame instead of being inlined here.
    func dashboardWidget(
        for placement: DashboardWidgetPlacementValue,
        kind: DashboardWidgetKind,
        preset: WidgetSizePreset,
        daypart: ResolvedDaypart,
        palette: DaypartPalette
    ) -> HomeDashboardWidget {
        HomeDashboardWidget(
            placement: placement,
            kind: kind,
            preset: preset,
            daypart: daypart,
            palette: palette,
            store: store,
            lifeOSStore: lifeOSStore,
            projectionAdapter: projectionAdapter,
            router: router,
            captureRouter: captureRouter,
            modePolicy: modePolicy,
            dashboardDensity: dashboardDensity,
            hasPlanningRepository: hasPlanningRepository,
            hasTrackFoundationRepository: hasTrackFoundationRepository,
            dayLoopSummary: dayLoopSummary,
            motionAnimation: motionAnimation,
            reduceMotion: reduceMotion,
            selectedMood: selectedMood,
            moodEnergy: moodEnergy,
            showsMoodDial: $showsMoodDial,
            expandedTaskWidgetIDs: $expandedTaskWidgetIDs,
            shortcut: tileDisplay(placement, kind, preset) == .shortcut,
            onOpenWidget: { kind in
                HomeWidgetRouteResolver.open(kind, router: router) { homeFocusCapture?.perform() }
            }
        )
    }

    /// The ritual row. Same reasoning as `dashboardWidget`: a concrete struct,
    /// not an inlined `some View`.
    func dayRitualEntry(palette: DaypartPalette) -> HomeDayRitualRow {
        HomeDayRitualRow(
            ritual: activeDayRitual,
            router: router,
            dayRitualSnoozeGeneration: $dayRitualSnoozeGeneration
        )
    }

    // MARK: - Loop spine

    var dashboardSectionTitle: String {
        let base = V2FeatureFlags.homeLoopSpineV1Enabled ? String(localized: "Your dashboard") : String(localized: "Your space")
        return store.isCustomizing ? String(localized: "\(base) · drag to reorder") : base
    }

    /// The day-loop stage Home is currently in; see `HomeDayLoopResolution`.
    var dayLoopStage: DayLoopStage {
        // Read so a snooze re-evaluates this without a full Home reload.
        _ = dayRitualSnoozeGeneration
        #if DEBUG && targetEnvironment(simulator)
        if HomeProductionEvidenceProfile.enabled, HomeProductionEvidenceProfile.arrangement == "closed" { return .rest }
        #endif
        return HomeDayLoopResolution.stage(
            closedToday: dayMarks.isClosed,
            openedToday: dayMarks.isOpened,
            // Already filtered by `PlanDriftPolicy`: one slipped block is a
            // normal day and stays at 0.
            driftCount: lifeOSStore.driftCount,
            // Low Energy changes the spine's *stage set*, not its visibility.
            suppressesRepair: router.dashboardMode == .lowEnergy,
            holdsRepair: repairReceiptIsShowing,
            now: HomeReferenceClock.now
        )
    }

    var activeDayRitual: HomeDayRitual? {
        // The first task card and the saved close can both move this row.
        // Offer it once the initial read settles, then keep it during refresh.
        guard lifeOSStore.loadState != .loading,
              planningRepository == nil || loadedDayMarks != nil else { return nil }
        let now = HomeReferenceClock.now
        let counts = lifeOSStore.hasLoadedCore ? HomeRitualCounts(
            today: lifeOSStore.openTasks(on: now), closing: lifeOSStore.openTasks(on: RitualWindow.day(for: now))
        ) : HomeRitualCounts()
        return HomeDayLoopResolution.ritual(
            for: dayLoopStage,
            marks: dayMarks,
            pickedCount: counts.picked,
            openCount: counts.open,
            leftCount: counts.left,
            closeIsSnoozed: DayCompassSnoozeStore().load(now: now, calendar: .current).isSnoozed(.eveningReview, at: now),
            now: now
        )
    }

    /// Tasks changed outside Home's own store: a ritual saved or undone, a move.
    func rereadTasks() {
        refreshContextSelection(boundary: .taskMutation, immediate: rootActivity.performsContinuousWork)
        Task { await refreshDayLoopStage() }
    }

    /// Refreshes `.rest` from the ledger. The receipt's applied/undone state is
    /// the record, so an undone close correctly reopens the ritual.
    func refreshDayLoopStage() async {
        guard let planningRepository else { return }
        ritualRevision &+= 1
        let revision = ritualRevision
        let now = HomeReferenceClock.now
        // Until 3 AM the day to close is the one before the day to start.
        let closeSource = DayCloseScenarioBuilder.receiptSource(for: PlanningDay(date: RitualWindow.day(for: now)))
        let openSource = DayOpenScenarioBuilder.receiptSource(for: PlanningDay(date: now))
        var marks = HomeDayMarks()
        marks.isClosed = (try? await planningRepository.hasAppliedReceipt(source: closeSource)) ?? false
        marks.isOpened = (try? await planningRepository.hasAppliedReceipt(source: openSource)) ?? false

        let horizon = Calendar.current.date(byAdding: .day, value: -(DayLoopLedger.defaultWindow + 1), to: now)
        if let records = try? await planningRepository.fetchMutationReceipts(since: horizon) {
            marks.mustDoFact = await HomeDayMarks.mustDoFact(
                source: openSource, in: records, on: now, reader: finishedTaskReader
            )
            guard revision == ritualRevision, !Task.isCancelled else { return }
            dayLoopSummary = DayLoopLedger.summarize(records: records, now: now)
            marks.openedAt = HomeDayMarks.appliedAt(source: openSource, in: records)
            marks.startedCount = HomeDayMarks.startedCount(source: openSource, in: records)
            marks.closedAt = HomeDayMarks.appliedAt(source: closeSource, in: records)
        }
        if revision == ritualRevision, !Task.isCancelled { loadedDayMarks = marks }
    }

}

private struct HomeWidgetColumn: LayoutValueKey {
    static let defaultValue = false
}

/// Keep the widgets, task rows and live session mounted while a window changes
/// width. Only their positions change. A single scroll view owns both panes.
struct FolioHomeLayout: Layout {
    let regular: Bool
    let editing: Bool
    let voiceOver: Bool
    let typeSize: DynamicTypeSize
    let hasSignals: Bool
    let signalsFirst: Bool

    struct Columns: Equatable {
        let width: CGFloat
        let activityWidth: CGFloat
        let signalsWidth: CGFloat
        let activityX: CGFloat
        let signalsX: CGFloat
        var isSplit: Bool { signalsWidth > 0 }
    }

    func columns(for proposedWidth: CGFloat) -> Columns {
        let width = proposedWidth.isFinite ? max(0, min(1080, proposedWidth)) : 1080
        let gap: CGFloat = 24
        // Leave 380 points for Now and two 154-point tiles with a 12-point gap.
        guard regular, !editing, !voiceOver, typeSize <= .large, hasSignals,
              width >= 380 + gap + 320 else {
            return Columns(width: width, activityWidth: width, signalsWidth: 0, activityX: 0, signalsX: 0)
        }
        let signals = max(320, ((width - gap) * 0.45).rounded(.down))
        let activity = width - gap - signals
        return Columns(
            width: width, activityWidth: activity, signalsWidth: signals,
            activityX: signalsFirst ? signals + gap : 0,
            signalsX: signalsFirst ? 0 : activity + gap
        )
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(columns(for: proposal.width ?? 680), subviews: subviews, origin: nil)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = arrange(columns(for: bounds.width), subviews: subviews, origin: bounds.origin)
    }

    private func arrange(_ columns: Columns, subviews: Subviews, origin: CGPoint?) -> CGSize {
        var activityHeight: CGFloat = 0
        var signalsHeight: CGFloat = 0
        for child in subviews {
            let isGrid = columns.isSplit && child[HomeWidgetColumn.self]
            let width = isGrid ? columns.signalsWidth : columns.activityWidth
            let proposal = ProposedViewSize(width: width, height: nil)
            let height = child.sizeThatFits(proposal).height
            if let origin {
                let x = isGrid ? columns.signalsX : columns.activityX
                let y = isGrid ? signalsHeight : activityHeight
                child.place(at: CGPoint(x: origin.x + x, y: origin.y + y), anchor: .topLeading, proposal: proposal)
            }
            if isGrid { signalsHeight += height } else { activityHeight += height }
        }
        return CGSize(width: columns.width, height: max(activityHeight, signalsHeight))
    }
}
