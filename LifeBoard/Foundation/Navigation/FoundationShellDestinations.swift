import SwiftUI
import SwiftData
import UIKit
import VisionKit

/// Root retention and destination construction: which roots stay built, what
/// each one renders, and the atmosphere and Home-card plumbing around them.
///
/// An `extension` rather than a new type: these read the shell's injected
/// dependencies and its `@State` directly, and rehousing them would mean
/// duplicating that list rather than separating anything.
extension FoundationShell {
    func retainedDestinationNavigation(
        _ destination: Destination,
        router: AppRouter,
        atmosphereSnapshot: AtmosphereSnapshot
    ) -> AnyView {
        guard destination != .eva || router.selectedDestination == .eva else {
            return AnyView(Color.clear.accessibilityHidden(true))
        }
        return AnyView(
            destinationNavigation(
                destination,
                router: router,
                atmosphereSnapshot: atmosphereSnapshot
            )
        )
    }

    func destinationNavigation(
        _ destination: Destination,
        router: AppRouter,
        atmosphereSnapshot: AtmosphereSnapshot
    ) -> some View {
        NavigationStack(path: pathBinding(for: destination)) {
            ZStack(alignment: .top) {
                activeAtmosphere(for: destination, snapshot: atmosphereSnapshot)
                ScreenScaffold(mode: .ambient, placement: .root(destination)) {
                    VStack(spacing: 0) {
                        // TabView safe-area insets do not reach the inner
                        // stack. Reserve the switcher's actual height in the
                        // root column so its glass can never cover the header.
                        if usesExpandedShell, router.path(for: destination).isEmpty {
                            Color.clear.frame(height: measuredSwitcherHeight)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                        if V2FeatureFlags.lifeBoardPremiumIAV5Enabled,
                           router.path(for: destination).isEmpty {
                            sharedRootHeader(destination, atmosphereSnapshot: atmosphereSnapshot)
                                .padding(.horizontal, 20)
                                .padding(.top, 8)
                                .padding(.bottom, 8)
                                .accessibilityIdentifier("\(destination.rawValue).header")
                        }
                        StableDestinationRoot {
                            destinationRoot(destination, router: router)
                        }
                        // Give the scrolling viewport a real lower edge. A clear
                        // safe-area inset still paints scrolled text under the dock.
                        .environment(\.lifeBoardShellBottomClearance, 0)
                        .padding(.bottom, router.path(for: destination).isEmpty
                            ? shellBottomReservation(for: destination) : 0)
                        .environment(\.sceneryIsUnderPaper, true)
                        .environment(\.lifeBoardRootActivity, RootActivityState(
                            isSelected: router.selectedDestination == destination && router.path(for: destination).isEmpty,
                            sceneIsActive: bridgedScenePhase == .active
                        ))
                    }
                }
                .toolbar(
                    V2FeatureFlags.lifeBoardPremiumIAV5Enabled ? .hidden : .visible,
                    for: .navigationBar
                )
            }
                .navigationDestination(for: AppRoute.self) { route in
                    if let transitionID = route.spatialTransitionID {
                        ZStack {
                            // The warp rides the background plane only. SurfaceCard
                            // content, text and charts must never distort.
                            activeAtmosphere(for: destination, snapshot: atmosphereSnapshot, route: route)
                                .lifeboardCardMorphWarp(
                                    origin: .center,
                                    trigger: routeTransitionTrigger
                                )
                            ScreenScaffold(
                                mode: route.screenMode,
                                placement: .root(destination),
                                readableWidth: route.readableWidthOverride
                            ) {
                                routeView(route)
                            }
                        }
                        .lifeBoardZoomDestination(sourceID: transitionID)
                        .toolbar(.visible, for: .navigationBar)
                        // Inline for every pushed route. The atmosphere is full
                        // bleed, so a large title had nothing pushing content
                        // below it and overprinted the first card ("Focus" over
                        // "Focus session not found", "Nutrition" over its hero).
                        .navigationBarTitleDisplayMode(.inline)
                        .onAppear {
                            routeTransitionTrigger &+= 1
                            router.acknowledgeRouteAppearance(route, in: destination)
                        }
                    } else {
                        ZStack {
                            activeAtmosphere(for: destination, snapshot: atmosphereSnapshot, route: route)
                            ScreenScaffold(
                                mode: route.screenMode,
                                placement: .root(destination),
                                readableWidth: route.readableWidthOverride
                            ) {
                                routeView(route)
                            }
                        }
                        .toolbar(.visible, for: .navigationBar)
                        .navigationBarTitleDisplayMode(.inline)
                        .onAppear {
                            router.acknowledgeRouteAppearance(route, in: destination)
                        }
                    }
                }
        }
        .environment(\.lifeBoardRootActivity, RootActivityState(
            isSelected: router.selectedDestination == destination,
            sceneIsActive: bridgedScenePhase == .active
        ))
        // On the stack, not the root: `.planDay`, `.planWeek` and `.backlog`
        // push a second `PlanRootView` as a sibling of the root, and one set
        // only on the root never reached it, so a rescue launched from a
        // pushed Plan closed without that Plan reloading.
        .environment(\.planRescueRefreshGeneration, planRescueRefreshGeneration)
        #if DEBUG && targetEnvironment(simulator)
        .modifier(ScreenReviewDriver(runtime: runtime, destination: destination) { taskID in
            guard let planDependencies else { return false }
            return await startFocusFromHome(taskID: taskID, dependencies: planDependencies, router: router)
        })
        #endif
        .environment(\.briefingRouter, router)
        .environment(\.briefingDestination, BriefingDestination { AnyView(routeView($0)) })
        .toolbarBackground(.hidden, for: .navigationBar)
        .background {
            if router.selectedDestination == destination, let route = router.path(for: destination).last, route != .search {
                Button("Search") { router.openSearch() }
                    .keyboardShortcut("f", modifiers: .command)
                    .frame(width: 0, height: 0)
                    .clipped()
                    .accessibilityHidden(true)
            }
        }
        .background(Color.clear)
        .onAppear {
            router.navigationRootDidMount(destination)
        }
        .background {
            RootInteractivityProbe(router: router, destination: destination, generation: router.selectionGeneration)
        }
        .overlay(alignment: .topLeading) {
            if ProcessInfo.processInfo.arguments.contains("-LIFEBOARD_UI_TEST_ANIMATIONS_ENABLED"),
               router.selectedDestination == destination,
               router.interactiveSelectionGeneration == router.selectionGeneration {
                Color.clear.frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityIdentifier("foundation.performance.interactive.\(destination.rawValue)")
                    .accessibilityLabel("Selection \(router.selectionGeneration) is interactive")
            }
        }
    }

    @ViewBuilder
    func activeAtmosphere(
        for destination: Destination,
        snapshot: AtmosphereSnapshot,
        route: AppRoute? = nil
    ) -> some View {
        if destination == runtime.router.selectedDestination {
            let front = runtime.router.path(for: destination).last == route
            RootScenicPaper(isRoot: route == nil, isHome: destination == .home,
                            isActive: front && bridgedScenePhase == .active,
                            snapshot: snapshot) {
                AdaptiveAtmosphere(
                    snapshot: snapshot,
                    placement: route.map { $0.screenMode == .focused ? .focusedPresentation : .secondary } ?? .root(destination),
                    requestedTier: runtime.preferences.renderingTier,
                    comfortProfile: runtime.preferences.comfortProfile
                )
            }
            .environment(\.lifeBoardRootActivity, RootActivityState(
                isSelected: front && route?.screenMode != .critical,
                sceneIsActive: bridgedScenePhase == .active
            ))
            // AdaptiveAtmosphere owns the phase transition. A second distortion
            // here would rasterize the live Metal view on every root change.
            .ignoresSafeArea()
        } else {
            Color.clear
        }
    }

}

extension FoundationShell {
    @MainActor
    func addCardToHome(
        _ kind: DashboardWidgetKind,
        size: WidgetSizePreset,
        from destination: Destination
    ) async {
        do {
            let before = try await dashboardLayoutRepository.fetchHome()
                ?? DashboardLayoutValue(
                    mode: .smart,
                    isDefault: true,
                    placements: CoreDataDashboardLayoutRepository.curatedHomePlacements()
                )
            var draft = HomeLayoutDraft(layout: before)
            let registry = DefaultDashboardWidgetRegistry.shared
            guard let descriptor = registry.descriptor(for: kind) else { return }
            if let existing = draft.current.placements.first(where: { $0.widgetKind == kind.rawValue }),
               descriptor.multiplicity == .singleton {
                draft.setVisible(true, id: existing.id)
                draft.resize(id: existing.id, to: size, registry: registry)
                draft.setOwnership(.pinned, id: existing.id)
                draft.setSource(.init(destination: destination), id: existing.id)
            } else {
                draft.add(kind: kind, size: size, registry: registry)
                if let added = draft.current.placements.last(where: { $0.widgetKind == kind.rawValue }) {
                    draft.setSource(.init(destination: destination), id: added.id)
                }
            }
            let after = try draft.committedLayout()
            try await dashboardLayoutRepository.saveHome(after)
            let transaction = HomeLayoutTransaction(before: before, after: after)
            withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)) {
                homeCardReceipt = .init(
                    title: String(localized: "Added \(descriptor.title) to Home"),
                    transaction: transaction
                )
            }
            Haptic.pick.play()
        } catch {
            runtime.router.activeAlert = .init(
                title: String(localized: "Couldn’t update Home"),
                message: String(localized: "Try again.")
            )
        }
    }

    /// Starts a 25-minute session on the task (Plan's default) and opens its
    /// surface. `false` leaves navigation to the caller, e.g. when a session is
    /// already running or the start failed.
    @MainActor
    func startFocusFromHome(
        taskID: UUID,
        hint: HomeStartFocusAction.Hint? = nil,
        dependencies: PlanFeatureDependencies,
        router: AppRouter
    ) async -> Bool {
        var estimate = hint?.duration
        var timeBlockID = hint?.timeBlockID
        if hint == nil {
            // Home had no plan loaded, so read today's block, or the estimate.
            let today = Calendar.current.startOfDay(for: Date())
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
            let blocks = try? await dependencies.planningRepository.fetchTimeBlocks(from: today, to: tomorrow)
            if let block = blocks?.first(where: { $0.taskID == taskID }) {
                timeBlockID = block.id
                estimate = block.duration
            } else {
                let task: TaskDefinition? = try? await withCheckedThrowingContinuation { continuation in
                    dependencies.taskDefinitionRepository.fetchTaskDefinition(id: taskID) { continuation.resume(with: $0) }
                }
                estimate = task?.estimatedDuration
            }
        }
        let outcome = await FocusQuickStart(commands: dependencies.focusCommands)
            .start(taskID: taskID, estimate: estimate, timeBlockID: timeBlockID, origin: .home)
        guard let sessionID = outcome.sessionID else { return false }
        // One step, race-safe: the root switch settles before the push.
        router.navigate(.focusSession(sessionID), in: .plan)
        return true
    }

    /// The same Eva root the tab renders, for the context sheet.
    func evaSheetRoot(router: AppRouter) -> AnyView {
        AnyView(EvaDestination(
            repository: trackFoundationRepository,
            phaseIIRepository: phaseIIRepository,
            planningRepository: planningRepository,
            habitProjectionService: CanonicalTrackHabitProjectionService(repository: habitRuntimeReadRepository),
            goalSampleProvider: goalSampleProvider,
            router: router
        )
        .environment(\.evaRitualPresenter, EvaRitualRouteFactory.presenter(router: router, planDependencies: planDependencies)))
    }

    private static var habitsTodayCapability: HomeHabitsTodayCapability {
        HomeHabitsTodayCapability(
            isAvailable: { CompositionRoot.shared.isConfiguredForRuntime },
            makeViewModel: { CompositionRoot.shared.makeHabitBoardViewModel() }
        )
    }

    func destinationRoot(
        _ destination: Destination,
        router: AppRouter
    ) -> AnyView {
        if destination == .home,
           showsReferenceHome == false {
            return AnyView(
                VStack(spacing: 0) {
                    AdaptiveHome(
                        projectionAdapter: homeProjectionAdapter,
                        preferences: runtime.preferences,
                        router: router,
                        captureRouter: runtime.captureRouter,
                        repository: dashboardLayoutRepository,
                        phaseIIRepository: phaseIIRepository,
                        planningRepository: planningRepository,
                        trackFoundationRepository: trackFoundationRepository,
                        goalSampleProvider: goalSampleProvider,
                        wellnessRepository: wellnessRepository,
                        nutritionRepository: nutritionRepository,
                        lifeMomentRepository: lifeMomentRepository,
                        // Getting-started cards scroll with Home as its first
                        // item. Pinned above the scroll view they never moved
                        // and pushed the whole day down; stacked, three of
                        // them could greet a new person at once.
                        gettingStarted: HomeGettingStartedCard(
                            viewModel: homeViewModel,
                            router: router,
                            captureRouter: runtime.captureRouter
                        ),
                        onCustomizationChanged: { isCustomizing in
                            homeIsCustomizing = isCustomizing
                        }
                    )
                    .environment(\.homeOpenOverdueRescue, HomeOpenOverdueRescueAction {
                        presentPlanOverdueRescue(.home(referenceDate: Date()))
                    })
                    .environment(\.homeStartFocus, planDependencies.map { dependencies in
                        HomeStartFocusAction { taskID, hint in
                            await startFocusFromHome(taskID: taskID, hint: hint, dependencies: dependencies, router: router)
                        }
                    })
                    // Home lives under Features/, which the architecture test
                    // keeps free of the composition root; the shell hands it
                    // the habit board as a capability instead.
                    .environment(\.homeHabitsToday, Self.habitsTodayCapability)
                }
            )
        } else if destination == .plan,
                  V2FeatureFlags.phase1ExecutionFlagshipEnabled,
                  let planDependencies {
            return AnyView(PlanRootView(
                dependencies: planDependencies,
                onOpenFocus: { router.push(.focusSession($0), in: .plan) },
                onAskEva: { router.presentEva(context: EvaLaunchContext(kind: .day, date: Date()), prompt: nil) },
                onOpenWeeklyPlanner: { router.push(.weeklyPlanningWorkspace(.week), in: .plan) },
                onOpenWeeklyReview: { router.push(.weeklyReview, in: .plan) },
                onOpenOverdueRescue: presentPlanOverdueRescue,
                onReviewCapture: { item in
                    // Filing an unreviewed capture goes through the ordinary task
                    // editor seeded with the raw text, so the parser's proposal is
                    // something the user confirms rather than inherits.
                    runtime.captureRouter.request(
                        CaptureRequest(kind: .task, source: .shell, prefilledText: item.title)
                    )
                },
                onOpenTask: { router.push(.taskDetail($0), in: .plan) },
                onOpenProject: { router.push(.project($0), in: .plan) },
                onNewTask: { runtime.captureRouter.request(kind: .task, source: .shell) },
                taskPane: { AnyView(TaskRouteView(id: $0, dependencies: planDependencies, router: router)) }
            ))
        } else if destination == .plan {
            return AnyView(PlanRollbackRouteView(router: router))
        } else if destination == .track,
                  V2FeatureFlags.trackFoundationsV2Enabled,
                  V2FeatureFlags.trackBehaviorFlagshipV1Enabled {
            return AnyView(TrackFoundationRootView(
                repository: trackFoundationRepository,
                phaseIIRepository: phaseIIRepository,
                habitProjectionService: CanonicalTrackHabitProjectionService(repository: habitRuntimeReadRepository),
                linkedMutationApplier: routineLinkedMutationApplier,
                goalSampleProvider: goalSampleProvider,
                starterPackMutationApplier: starterPackMutationApplier,
                habitRecoveryMutationApplier: habitRecoveryMutationApplier,
                sourcePickerRepository: ComposedTypedSourcePickerRepository(
                    planningProjection: planningRepository,
                    trackFoundation: trackFoundationRepository,
                    phaseII: phaseIIRepository,
                    habitRuntime: habitRuntimeReadRepository
                ),
                nutritionRepository: nutritionRepository,
                lifeMomentRepository: lifeMomentRepository,
                wellnessRepository: wellnessRepository,
                router: router,
                onOpenRoute: { router.push($0, in: .track) },
                onOpenHabitBoard: { router.push(.habitBoard, in: .track) },
                onOpenHealth: { router.push(.health, in: .track) }
            )
            .environment(\.homeHabitsToday, Self.habitsTodayCapability))
        } else if destination == .track {
            return AnyView(BehaviorAreaRouteView(
                repository: phaseIIRepository,
                initialArea: .medication,
                onOpenHabitBoard: { router.push(.habitBoard, in: .track) },
                onOpenHealth: { router.push(.health, in: .track) }
            ))
        } else if destination == .home {
            return AnyView(ReferenceDashboard(preferences: runtime.preferences)
                .navigationTitle("Home")
                .navigationBarTitleDisplayMode(.inline)
            )
        } else if destination == .journal {
            return AnyView(
                JournalModuleView(repository: phaseIIRepository, initialSection: .today, router: router)
                    .environment(\.journalDayFacts, journalDayFactsCapability)
                    .marksJournalContentVisible()
            )
        } else if destination == .insights {
            return AnyView(InsightsDestination(
                repository: trackFoundationRepository,
                phaseIIRepository: phaseIIRepository,
                wellnessRepository: wellnessRepository,
                planningRepository: planningRepository,
                gamificationRepository: gamificationRepository,
                habitProjectionService: CanonicalTrackHabitProjectionService(repository: habitRuntimeReadRepository),
                goalSampleProvider: goalSampleProvider,
                router: router
            ))
        } else if destination == .eva {
            return AnyView(EvaDestination(
                repository: trackFoundationRepository,
                phaseIIRepository: phaseIIRepository,
                planningRepository: planningRepository,
                habitProjectionService: CanonicalTrackHabitProjectionService(repository: habitRuntimeReadRepository),
                goalSampleProvider: goalSampleProvider,
                router: router,
                onComposerFocusChange: updateEvaComposerFocus
            )
            .environment(\.evaRitualPresenter, EvaRitualRouteFactory.presenter(router: router, planDependencies: planDependencies)))
        }
        return AnyView(EmptyView())
    }
}

/// Re-armed on selection without replacing the retained navigation hierarchy.
private struct RootInteractivityProbe: UIViewRepresentable {
    let router: AppRouter
    let destination: Destination
    let generation: UInt64

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: ProbeView, context: Context) {
        view.report = { [weak router] in
            guard let router, router.selectedDestination == destination else { return }
            router.navigationRootDidBecomeInteractive(destination, generation: generation)
        }
        view.setNeedsLayout()
    }

    final class ProbeView: UIView {
        var report: (() -> Void)?
        override func layoutSubviews() {
            super.layoutSubviews()
            guard window != nil, bounds.width > 0, bounds.height > 0 else { return }
            // The host must have mounted a usable scroll control, not just a background.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                func containsControl(_ view: UIView) -> Bool {
                    guard !view.isHidden, view.alpha > 0, view.isUserInteractionEnabled else { return false }
                    let rect = view.convert(view.bounds, to: window)
                    guard rect.intersects(window.bounds) else { return false }
                    if let scroll = view as? UIScrollView, scroll.isScrollEnabled,
                       scroll.bounds.width > 0, scroll.bounds.height > 0 {
                        let visible = rect.intersection(window.bounds)
                        let point = CGPoint(x: visible.midX, y: visible.midY)
                        if let hit = window.hitTest(point, with: nil), hit.isDescendant(of: scroll) {
                            return true
                        }
                    }
                    return view.subviews.contains(where: containsControl)
                }
                // SwiftUI inserts a platform-view host around representable
                // backgrounds. Walk past those hosts; a window hit test proves
                // that the control belongs to the frontmost usable content.
                var container = self.superview
                while let current = container, current !== window {
                    if containsControl(current) { self.report?(); return }
                    container = current.superview
                }
            }
        }
    }
}

/// At most one "getting started" card on Home, in priority order: the first
/// action the person chose during onboarding, then the onboarding guidance
/// banner, then the Setup Center invitation.
///
/// A `struct: View` rather than a computed property in the shell body: Debug
/// builds run at `-Onone`, where a computed `some View` is inlined into its
/// caller's frame, and the shell root is already close to the main thread's
/// stack budget.
struct HomeGettingStartedCard: View {
    @ObservedObject var viewModel: HomeViewModel
    let router: AppRouter
    let captureRouter: CaptureRouter
    /// Presence only — the card decodes its own contents.
    @AppStorage(OnboardingFirstAction.key) private var firstActionReceipt = Data()

    var body: some View {
        Group {
            if firstActionReceipt.isEmpty == false {
                OnboardingFirstActionCard(
                    onOpenTask: { router.push(.taskDetail($0), in: .home) },
                    onCreateTask: { captureRouter.request(CaptureRequest(kind: .task, source: .shell)) }
                )
            } else if let model = viewModel.onboardingGuidanceModel {
                // The banner, its model and its copy were all finished, but it
                // had zero call sites: `HomeOverlaySnapshot.guidanceState` was
                // hardcoded `nil`, and that snapshot feeds the legacy Home
                // pipeline anyway — `AdaptiveHome` never reads it.
                HomeOnboardingGuidanceBannerHost(model: model) { setupCenter }
            } else {
                setupCenter
            }
        }
    }

    private var setupCenter: SetupCenterHomeCard {
        SetupCenterHomeCard(
            calendarIntegrationService: viewModel.calendarIntegrationService,
            healthStore: HealthCoordinator.shared.connectionStore
        ) {
            router.push(.settingsDetail(.setupCenter), in: .home)
        }
    }
}

private struct HomeOnboardingGuidanceBannerHost<Fallback: View>: View {
    @ObservedObject var model: HomeOnboardingGuidanceModel
    /// Shown when there is no guidance to give, so only one card is up.
    @ViewBuilder let fallback: () -> Fallback

    var body: some View {
        if let state = model.state {
            HomeOnboardingGuidanceBanner(
                state: state,
                onStart: { model.start() },
                onDismiss: { model.clear() }
            )
            .padding(.horizontal, 20)
            .transition(.opacity.combined(with: .move(edge: .top)))
        } else {
            fallback()
        }
    }
}
