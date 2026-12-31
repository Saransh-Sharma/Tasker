import LifeBoardDomain
import SwiftUI
import UIKit

struct PlanRootView: View {
    @State private var observedCalendars = WorkspacePreferencesStore.shared.load().selectedCalendarIDs
    private let onOpenFocus: (UUID) -> Void
    private let onAskEva: () -> Void
    private let onOpenWeeklyPlanner: () -> Void
    private let onOpenWeeklyReview: () -> Void
    private let onOpenOverdueRescue: (OverdueRescueLaunchContext) -> Void
    private let makeInboxTaskEditor: @MainActor () -> AddTaskViewModel
    private let onOpenTask: (UUID) -> Void
    private let onOpenProject: (UUID) -> Void
    private let onNewTask: (() -> Void)?
    private let taskPane: (@MainActor (UUID) -> AnyView)?
    private let taskBatchCoordinator: TaskBatchMutationCoordinator
    private let projectTemplateService: ProjectTemplateInstantiationService
    private let projectRepository: any ProjectRepositoryProtocol
    private let sectionRepository: (any SectionRepositoryProtocol)?
    private let tagRepository: any TagRepositoryProtocol
    @Environment(\.planRescueRefreshGeneration) private var rescueRefreshGeneration
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    private var usesTimeline: Bool {
        lens == .day && !showsAgenda
    }
    private var showsAgenda: Bool {
        dayPresentation == .agenda || dynamicTypeSize.isAccessibilitySize || voiceOverEnabled
    }
    /// Make it fit works on today. The agenda shows it on its capacity card, so
    /// the header offers it on the canvas only.
    private var offersMakeItFit: Bool {
        V2FeatureFlags.evaMakeItFitTodayV1Enabled && !showsAgenda
            && store.selectedDay.isSameDay(as: PlanningDay(date: Date()))
    }
    private var today: HomeDayFacts? {
        guard let plan = store.daySnapshot, plan.day.isSameDay(as: PlanningDay(date: Date())) else { return nil }
        let open = HomeDayFacts.openTasks(in: store.tasks, plan: plan, now: Date())
        return .make(openTasks: open, plan: plan, now: Date())
    }
    @State var store: PlanStore
    @State private var inboxStore: InboxStore
    @State private var taskExecutionStore: TaskExecutionStore
    @State private var lens: PlanLens = .day
    #if DEBUG && targetEnvironment(simulator)
    @State private var reviewRestore: (PlanLens, PlanDayPresentation, BacklogDurationFilter, BacklogReadinessFilter)?
    #endif
    @State private var dayPresentation: PlanDayPresentation = .canvas
    @State private var scheduleGrouping: PlanScheduleGrouping = .timeOfDay
    @State private var showsBlockComposer = false
    @State private var showsWorkingHours = false
    @State private var showsTaskLibrary = false
    @State private var showsProjectTemplates = false
    @State private var showsProjects = false
    @State private var showsMakeItFitToday = false
    @State private var projectTemplateReceipt: ProjectTemplateCreationReceipt?
    @State var projectTemplateError: String?
    @State var selectedTaskIDs: Set<UUID> = []
    @State var pendingBacklogDeletionTaskIDs: Set<UUID> = []
    @State var showsBacklogDeletionConfirmation = false
    @FocusState private var focusedWeekTaskID: UUID?
    @State private var backlogSearch = ""
    @State private var backlogContextFilter: BacklogContextFilter = .all
    @State private var backlogReadinessFilter: BacklogReadinessFilter = .all
    @State private var backlogEnergyFilter: BacklogEnergyFilter = .all
    @State private var backlogDurationFilter: BacklogDurationFilter = .all
    @State private var backlogProjectFilter: BacklogProjectFilter = .all
    @State private var focusReflectionEnergy = 3
    @State private var focusReflectionNote = ""
    @State private var pendingFocusSetup: FocusSetupContext?
    @State private var focusEndAlarm = FocusEndAlarmOption()
    @State private var pendingFocusEndOutcome: FocusCompletionOutcome?
    @Environment(PresentationPreferences.self) private var preferences
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.lifeBoardAtmosphereIsHosted) private var atmosphereIsHosted
    @Environment(\.lifeBoardRootActivity) private var rootActivity
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var paneSelection = PlanPaneSelection()
    @State private var contentWidth: CGFloat = 0
    private static let sideMargin: CGFloat = 20

    private var sidePane: PlanSidePane? {
        PlanSidePane.resolve(
            lens: lens,
            fits: PlanPaneLayout.sidePaneFits(
                contentWidth: contentWidth,
                isRegular: horizontalSizeClass == .regular,
                isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
            ),
            selectedTaskID: paneSelection.taskID
        )
    }

    init(
        dependencies: PlanFeatureDependencies,
        initialLens: PlanLens? = nil,
        onOpenFocus: @escaping (UUID) -> Void = { _ in },
        onAskEva: @escaping () -> Void = {},
        onOpenWeeklyPlanner: @escaping () -> Void = {},
        onOpenWeeklyReview: @escaping () -> Void = {},
        onOpenOverdueRescue: @escaping (OverdueRescueLaunchContext) -> Void = { _ in },
        makeInboxTaskEditor: (@MainActor () -> AddTaskViewModel)? = nil,
        // Unused: the Inbox presents its own editor. Kept until the shell stops
        // passing it.
        onReviewCapture: @escaping (InboxItem) -> Void = { _ in },
        onOpenTask: @escaping (UUID) -> Void = { _ in },
        onOpenProject: @escaping (UUID) -> Void = { _ in },
        onNewTask: (() -> Void)? = nil,
        /// The shell's task screen, to sit beside the day on a wide window.
        /// Without it a task opens as its own screen at every width.
        taskPane: (@MainActor (UUID) -> AnyView)? = nil
    ) {
        let repository = dependencies.planningRepository
        _store = State(initialValue: PlanStore(
            planningRepository: repository,
            blockRepository: repository,
            scenarioCoordinator: DefaultPlanningScenarioCoordinator(
                planning: repository,
                mutations: repository
            ),
            taskDefinitionRepository: dependencies.taskDefinitionRepository,
            focusCommands: dependencies.focusCommands,
            calendar: XPCalculationService.weekCalendar(startingOn: WorkspacePreferencesStore.shared.load().weekStartsOn)
        ))
        _inboxStore = State(
            initialValue: InboxStore(
                reader: InboxReader(repository: repository),
                planningRepository: repository,
                mutationRepository: repository,
                commitCoordinator: dependencies.inboxCommitCoordinator
            )
        )
        _taskExecutionStore = State(
            initialValue: TaskExecutionStore(
                query: TaskExecutionQuery(scope: .all, sort: .recentlyUpdated),
                projection: dependencies.taskExecutionProjection
            )
        )
        _lens = State(initialValue: initialLens ?? PlanLensRestoration.load())
        self.onOpenFocus = onOpenFocus
        self.onAskEva = onAskEva
        self.onOpenWeeklyPlanner = onOpenWeeklyPlanner
        self.onOpenWeeklyReview = onOpenWeeklyReview
        self.onOpenOverdueRescue = onOpenOverdueRescue
        self.makeInboxTaskEditor = makeInboxTaskEditor ?? { dependencies.makeInboxTaskEditor() }
        self.onOpenTask = onOpenTask
        self.onOpenProject = onOpenProject
        self.onNewTask = onNewTask
        self.taskPane = taskPane
        taskBatchCoordinator = dependencies.taskBatchMutationCoordinator
        projectTemplateService = dependencies.projectTemplateInstantiationService
        projectRepository = dependencies.projectRepository
        sectionRepository = dependencies.sectionRepository
        tagRepository = dependencies.tagRepository
    }


    // The chain that used to hang off this `body` directly — a toolbar, five
    // sheets, a safe-area inset, two alerts and a confirmation dialog — put the
    // whole thing past the type checker's budget once the sections became
    // structs. Each group is applied by its own generic function so the solver
    // sees four small expressions instead of one 120-line one.
    var body: some View {
        withAlerts(withSheets(withLifecycle(withProjects(chrome))))
    }

    private var chrome: some View {
        canvas
            .navigationTitle("Plan")
            .navigationBarTitleDisplayMode(.inline)
    }

    private var canvas: some View {
        ZStack(alignment: .top) {
            Color.clear.ignoresSafeArea()
            if atmosphereIsHosted == false {
                ScenicBackdrop(
                    scene: .plan,
                    daypart: preferences.resolvedDaypart(),
                    requestedTier: preferences.renderingTier,
                    comfortProfile: preferences.comfortProfile
                )
                .frame(height: 230)
                .clipped()
                .ignoresSafeArea(edges: .top)
            }

            PlanRootScrollContainer(fillsHeight: usesTimeline || sidePane != nil) {
                VStack(spacing: 16) {
                    HStack(spacing: 8) {
                        LensPicker(
                            "Plan lens",
                            selection: $lens,
                            values: PlanLens.allCases,
                            identifierPrefix: "plan.lens",
                            title: \.rawValue,
                            identifier: \.rawValue
                        )
                        PlanActionsMenu(
                            onStartFocus: startFocusSession,
                            onNewProjectFromTemplate: { showsProjectTemplates = true },
                            onOpenProjects: { showsProjects = true },
                            onAskEva: lens == .day ? onAskEva : nil,
                            onEditWorkingHours: lens == .day ? { showsWorkingHours = true } : nil,
                            showsZoom: usesTimeline
                        )
                    }

                    if PlanOrientationBar.isShown(on: lens) {
                        let facts = today
                        let overrun = SlippingDay.overrun(in: facts, now: Date())
                        PlanOrientationBar(
                            store: store,
                            lens: lens,
                            overrun: SlippingDayLog.shared.allows() ? overrun : nil,
                            onEditWorkingHours: { showsWorkingHours = true },
                            onMakeItFit: offersMakeItFit ? { showsMakeItFitToday = true } : nil,
                            presentation: .init(
                                showsAgenda: showsAgenda,
                                isForced: dynamicTypeSize.isAccessibilitySize || voiceOverEnabled,
                                toggle: { dayPresentation = dayPresentation == .canvas ? .agenda : .canvas }
                            )
                        )
                        .notesSlippingDay(isOver: facts == nil ? nil : overrun != nil)
                    }

                    switch lens {
                    case .inbox: inboxContent
                    case .day:
                        PlanDaySection(
                            store: store,
                            lens: lens,
                            dayPresentation: $dayPresentation,
                            scheduleGrouping: $scheduleGrouping,
                            showsBlockComposer: $showsBlockComposer,
                            showsWorkingHours: $showsWorkingHours,
                            selectedTaskIDs: $selectedTaskIDs,
                            pendingBacklogDeletionTaskIDs: $pendingBacklogDeletionTaskIDs,
                            showsBacklogDeletionConfirmation: $showsBacklogDeletionConfirmation,
                            pendingFocusSetup: $pendingFocusSetup,
                            pendingFocusEndOutcome: $pendingFocusEndOutcome,
                            focusReflectionEnergy: $focusReflectionEnergy,
                            focusReflectionNote: $focusReflectionNote,
                            onAskEva: onAskEva,
                            onMakeItFit: { showsMakeItFitToday = true },
                            onOpenTask: openFromDay,
                            onOpenOverdueRescue: onOpenOverdueRescue,
                            sidePane: sidePane,
                            paneSelection: paneSelection,
                            taskPane: taskPane,
                            onOpenFullTask: onOpenTask,
                            focusedTaskID: $focusedWeekTaskID
                        )
                    case .week: weekContent
                    case .backlog:
                        PlanBacklogSection(
                            store: store,
                            lens: lens,
                            showsTaskLibrary: $showsTaskLibrary,
                            backlogSearch: $backlogSearch,
                            backlogContextFilter: $backlogContextFilter,
                            backlogReadinessFilter: $backlogReadinessFilter,
                            backlogEnergyFilter: $backlogEnergyFilter,
                            backlogDurationFilter: $backlogDurationFilter,
                            backlogProjectFilter: $backlogProjectFilter,
                            selectedTaskIDs: $selectedTaskIDs,
                            pendingBacklogDeletionTaskIDs: $pendingBacklogDeletionTaskIDs,
                            showsBacklogDeletionConfirmation: $showsBacklogDeletionConfirmation,
                            pendingFocusSetup: $pendingFocusSetup,
                            onOpenTask: onOpenTask
                        )
                    }
                }
                .padding(.horizontal, Self.sideMargin)
                .padding(.bottom, usesTimeline || sidePane != nil ? 8 : 40)
            }
            .background { shortcuts }
            .planMoveSheet(store: store)
            // Outside the Move sheet, which offers "First 10 minutes".
            .environment(\.homeStartFocus, quickFocus)
            .refreshable { await store.load() }
            .lifeBoardReportsComposerScroll()
            // A containing element: without it this identifier is stamped onto
            // every child and hides theirs (the orientation bar's "plan.header"
            // on pushed Plan routes, which have no shared root header).
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("foundation.plan.scroll")
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 - Self.sideMargin * 2 }
    }
}

// MARK: - Two panes on a wide window

extension PlanRootView {
    @ViewBuilder
    private var weekContent: some View {
        let isBesideBacklog = sidePane == .backlog
        let week = PlanWeekSection(
            store: store,
            lens: $lens,
            focusedWeekTaskID: $focusedWeekTaskID,
            onOpenTask: onOpenTask,
            onOpenWeeklyPlanner: onOpenWeeklyPlanner,
            onOpenWeeklyReview: onOpenWeeklyReview,
            isBesideBacklog: isBesideBacklog
        )
        if isBesideBacklog {
            HStack(alignment: .top, spacing: PlanPaneLayout.spacing) {
                PlanWeekBacklogPane(store: store, focusedTaskID: $focusedWeekTaskID) { backlogRow($0) }
                ScrollView { week.padding(.bottom, 40) }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Week")
            }
        } else {
            week
        }
    }

    /// The week's row menu, not Backlog's: selecting and deleting belong to the
    /// lens that shows their bar and their Undo.
    private func backlogRow(_ task: PlanningTaskSummary) -> some View {
        PlanTaskCard(
            store: store,
            task: task,
            lens: .week,
            selectedTaskIDs: $selectedTaskIDs,
            pendingBacklogDeletionTaskIDs: $pendingBacklogDeletionTaskIDs,
            showsBacklogDeletionConfirmation: $showsBacklogDeletionConfirmation,
            pendingFocusSetup: $pendingFocusSetup,
            onOpenTask: onOpenTask
        )
    }

    private func openFromDay(_ id: UUID) {
        if sidePane != nil, taskPane != nil {
            paneSelection.open(id)
        } else {
            onOpenTask(id)
        }
    }

    private var shortcuts: some View {
        PlanKeyboardShortcuts(
            isActive: rootActivity.performsContinuousWork,
            moveTargets: PlanPaneLayout.moveTargets(
                lens: lens,
                sidePane: sidePane,
                focusedTaskID: focusedWeekTaskID,
                selectedTaskIDs: selectedTaskIDs
            ),
            onNewTask: onNewTask,
            onMoved: { if lens == .backlog { selectedTaskIDs.removeAll() } }
        )
        // The editor in the pane reads its task once, so it follows what Plan
        // and other tabs saved since.
        .onChange(of: store.lastMutationReceiptID) { _, _ in
            paneSelection.planDidChange(openTaskIDs: Set(store.tasks.map(\.id)))
        }
        .onChange(of: store.tasks) { _, tasks in
            paneSelection.tasksDidLoad(Set(tasks.map(\.id)))
        }
        .onChange(of: rootActivity.isSelected) { _, isSelected in
            if isSelected { paneSelection.reloadEditor() }
        }
    }
}

extension PlanRootView {
    /// Plan's root draws its own header and hides the navigation bar, so the
    /// toolbar that used to hold these two actions was invisible at the root.
    /// They now live in the orientation bar's menu, on every Plan surface.
    private func startFocusSession() {
        pendingFocusSetup = .init(
            taskID: nil,
            timeBlockID: nil,
            title: String(localized: "Focus session"),
            suggestedDuration: 25 * 60,
            subtaskID: nil
        )
    }

    /// One tap from a task or block to a running session, the way Home's Now
    /// card starts one. A start that fails raises Plan's alert.
    private var quickFocus: HomeStartFocusAction {
        HomeStartFocusAction { taskID, hint in
            let started = await store.startFocus(
                taskID: taskID,
                timeBlockID: hint?.timeBlockID,
                targetDuration: hint?.duration ?? PlanQuickFocus.defaultDuration
            )
            guard started, let session = store.activeFocusSession else {
                Haptic.fail.play()
                return false
            }
            Haptic.commit.play()
            onOpenFocus(session.id)
            return true
        }
    }

    private func withProjects<Content: View>(_ content: Content) -> some View {
        content.projectsSheet(
            isPresented: $showsProjects, repository: projectRepository, templates: projectTemplateService, tasks: store.tasks,
            onCreated: { projectTemplateReceipt = $0 }, onOpenProject: onOpenProject
        )
    }

    private func withLifecycle<Content: View>(_ content: Content) -> some View {
        content
            .task(id: PlanActivityTaskID(activity: rootActivity, rescueGeneration: rescueRefreshGeneration)) {
                guard rootActivity.performsContinuousWork else { return }
                await store.load()
                if let (day, scenario) = HomePlanningHandoff.pending {
                    HomePlanningHandoff.pending = nil
                    store.selectedDay = day
                    await store.load()
                    store.adoptScenario(scenario)
                    lens = .day
                }
                await consumeDayHandoff()
            }
            .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
                let selected = WorkspacePreferencesStore.shared.load().selectedCalendarIDs
                guard selected != observedCalendars else { return }
                observedCalendars = selected
                store.calendarChoiceChanged()
                if rootActivity.performsContinuousWork { Task { await store.load() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: PlanDayHandoff.didRequest)) { _ in
                Task { await consumeDayHandoff() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                Task { await store.rollToToday() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                Task { await store.rollToToday() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
                Task { await store.rollToToday() }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await store.rollToToday() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .foundationDomainMaintenanceCommitted)) { _ in
                guard rootActivity.performsContinuousWork else { return }
                Task { await store.load() }
            }
            // The Inbox writes tasks outside `store`. Its receipt id changes with
            // every decision and every Undo, after the write has landed.
            .onChange(of: inboxStore.lastSummaryID) { _, _ in
                Task { await store.load() }
            }
            // A task deleted, moved or edited on another screen.
            .onReceive(NotificationCenter.default.publisher(for: .homeTaskMutation).receive(on: RunLoop.main)) { _ in
                guard rootActivity.performsContinuousWork else { return }
                Task { await store.load() }
            }
            #if DEBUG && targetEnvironment(simulator)
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("FolioReviewPlan"))) { notification in
                guard let route = notification.object as? String,
                      ProcessInfo.processInfo.arguments.contains("-UI_TESTING"),
                      ProcessInfo.processInfo.arguments.contains("-DISABLE_CLOUD_SYNC"),
                      ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-LIFEBOARD_REVIEW=") }) else { return }
                reviewPresentation(route)
            }
            #endif
            .onChange(of: lens) { _, selectedLens in
                #if DEBUG && targetEnvironment(simulator)
                if reviewRestore != nil { return }
                #endif
                PlanLensRestoration.save(selectedLens)
            }
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Exercise the real root's controls without persisting a lens change.
    private func reviewPresentation(_ route: String) {
        if route == "dismiss" {
            guard let previous = reviewRestore else { return }
            showsBlockComposer = false
            showsWorkingHours = false
            showsTaskLibrary = false
            showsProjectTemplates = false
            showsProjects = false
            showsMakeItFitToday = false
            pendingFocusSetup = nil
            (lens, dayPresentation, backlogDurationFilter, backlogReadinessFilter) = previous
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                reviewRestore = nil
            }
            return
        }
        guard rootActivity.performsContinuousWork, reviewRestore == nil else { return }
        reviewRestore = (lens, dayPresentation, backlogDurationFilter, backlogReadinessFilter)
        switch route {
        case "inbox": lens = .inbox
        case "agenda": lens = .day; dayPresentation = .agenda
        case "workingHours": showsWorkingHours = true
        case "makeItFit": showsMakeItFitToday = true
        case "projects": showsProjects = true
        case "projectTemplates": showsProjectTemplates = true
        case "taskLibrary": showsTaskLibrary = true
        case "planBlock": showsBlockComposer = true
        case "focusSetup":
            guard let task = store.tasks.first(where: { $0.id == HomeProductionEvidenceProfile.reviewTask }) else { return }
            pendingFocusSetup = FocusSetupContext(taskID: task.id, title: task.title, suggestedDuration: task.estimatedDuration ?? 1500)
        case "backlogQuick": lens = .backlog; backlogDurationFilter = .quick
        case "backlogBlocked": lens = .backlog; backlogReadinessFilter = .blocked
        default: break
        }
    }
    #endif

    /// "Show in Plan" from a task: lands on the task's day, in the Day lens.
    private func consumeDayHandoff() async {
        guard let day = PlanDayHandoff.pendingDay else { return }
        PlanDayHandoff.pendingDay = nil
        lens = .day
        await store.select(day: day)
    }

    private func withSheets<Content: View>(_ content: Content) -> some View {
        content
            .sheet(isPresented: $showsBlockComposer) {
                PlanBlockComposer(day: store.selectedDay) { title, start, duration in
                    Task { await store.createBlock(title: title, start: start, duration: duration) }
                }
                .presentationDetents([.medium])
            }
            .sheet(isPresented: $showsWorkingHours) {
                PlanWorkingHoursComposer(store: store)
            }
            .sheet(isPresented: $showsTaskLibrary) {
                NavigationStack {
                    TaskExecutionLibraryView(
                        store: taskExecutionStore,
                        batchCoordinator: taskBatchCoordinator,
                        projectRepository: projectRepository,
                        sectionRepository: sectionRepository,
                        tagRepository: tagRepository
                    ) { taskID in
                        showsTaskLibrary = false
                        onOpenTask(taskID)
                    }
                }
            }
            .sheet(isPresented: $showsProjectTemplates) {
                ProjectTemplatePicker(
                    service: projectTemplateService
                ) { receipt in
                    projectTemplateReceipt = receipt
                    showsProjectTemplates = false
                }
            }
            .makeItFitSheet(isPresented: $showsMakeItFitToday, onOpenFocus: { onOpenFocus($0) }) { result in
                store.adoptMove(result)
                Task { await store.load() }
            }
            .sheet(item: $pendingFocusSetup) { context in
                FocusSetupSheet(
                    context: context,
                    onCancel: { pendingFocusSetup = nil },
                    onStart: { mode, intention in
                        pendingFocusSetup = nil
                        let ringsAtEnd = focusEndAlarm.isOn && mode.initialTargetDuration > 0
                        Task {
                            let started = await store.startFocus(
                                taskID: context.taskID,
                                timeBlockID: context.timeBlockID,
                                targetDuration: mode.initialTargetDuration,
                                mode: mode,
                                intention: intention,
                                subtaskID: context.subtaskID
                            )
                            // Entering a focus session was the quietest action in
                            // the app while dragging a calendar block fired six
                            // haptics. It commits, so it gets the commit haptic —
                            // after the store confirms the session exists, never
                            // for a start that failed. Unscoped sessions open too.
                            guard started, let session = store.activeFocusSession else { return }
                            if ringsAtEnd { await FocusNotificationFallbackCoordinator.shared.ringAtEnd(of: session.id) }
                            Haptic.commit.play()
                            onOpenFocus(session.id)
                        }
                    }
                )
                .environment(\.focusEndAlarmOption, focusEndAlarm)
                // Chosen for one session at a time.
                .onAppear { focusEndAlarm = FocusEndAlarmOption() }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let receipt = projectTemplateReceipt {
                    projectTemplateReceiptBar(receipt)
                } else if let restored = CaptureBatchUndo.restored {
                    RestoredCaptureBar(receipt: restored).id(restored.id)
                }
            }
    }

    /// One of six hand-rolled receipt bars in the app, now the shared one.
    ///
    /// What the local version got wrong and `ReceiptBar` fixes: it laid Undo and
    /// Open out in a fixed `HStack`, so at accessibility text sizes the message
    /// and both controls competed for one line. The shared bar stacks them.
    private func projectTemplateReceiptBar(
        _ receipt: ProjectTemplateCreationReceipt
    ) -> some View {
        ReceiptBar(
            ActionReceiptPresentation(
                id: receipt.createdProject.id,
                message: "Project created",
                detail: receipt.createdProject.name
            ),
            undo: {
                Task {
                    do {
                        try await projectTemplateService.undo(receipt)
                        projectTemplateReceipt = nil
                    } catch {
                        projectTemplateError = error.localizedDescription
                    }
                }
            },
            destination: .init(title: "Open") {
                onOpenProject(receipt.createdProject.id)
            },
            onDismiss: { projectTemplateReceipt = nil }
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .accessibilityIdentifier("plan.projectTemplates.receipt")
    }

    private var inboxContent: some View {
        InboxView(store: inboxStore, makeTaskEditor: makeInboxTaskEditor)
    }
}

/// A day another surface asked Plan to show — the task editor's "Show in Plan".
///
/// Plan's store belongs to the root view, so a caller cannot select a day on
/// it directly. The request is left here and announced; whichever Plan root
/// is mounted consumes it, and one mounted later picks it up when it loads.
@MainActor
enum PlanDayHandoff {
    static var pendingDay: PlanningDay?
    static let didRequest = Notification.Name("lifeboard.plan.showDay")

    static func request(_ day: PlanningDay) {
        pendingDay = day
        NotificationCenter.default.post(name: didRequest, object: nil)
    }
}

private struct PlanActivityTaskID: Hashable {
    let activity: RootActivityState
    let rescueGeneration: Int
}

// MARK: - Shared section vocabulary
//
// Debug builds at `-Onone`, so every SwiftUI temporary gets its own stack slot
// and a computed `some View` property is inlined into its caller's frame. A root
// whose sections are all computed properties therefore builds its entire view
// value inside two frames and walks off the 1 MB main stack during generic
// metadata instantiation — `EXC_BAD_ACCESS (code=2)`, top frame
// `swift::SubstGenericParametersFromMetadata`. Release (`-O`) coalesces the
// slots, so it only ever reproduces in Debug.
//
// The fix is that each `LazyVStack` child is a `struct: View`, which gets its own
// `body` call and therefore its own frame. This mirrors the same repair already
// made in `LifeBoardTrackFoundationViews.swift`.

private struct PlanRootScrollContainer<Content: View>: View {
    let fillsHeight: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.lifeBoardShellBottomClearance) private var shellBottomClearance
    var body: some View {
        if fillsHeight {
            // Scrolling lenses let content pass under the floating composer and
            // dock; a fixed-height day cannot scroll out from under them, so it
            // stops above that chrome instead (and the drawer stays reachable).
            VStack(spacing: 0) {
                content().frame(maxHeight: .infinity, alignment: .top)
                Color.clear.frame(height: shellBottomClearance)
            }
        } else {
            ScrollView { content() }
                // The shell's inset stops at the navigation stack, so the last
                // row's "…" came to rest under the composer.
                .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: shellBottomClearance) }
        }
    }
}



private struct RestoredCaptureBar: View {
    let receipt: DurableReceipt
    @State private var pending = false
    @State private var failed = false

    var body: some View {
        ReceiptBar(
            ActionReceiptPresentation(
                id: receipt.id,
                message: receipt.message,
                detail: failed ? String(localized: "Couldn’t undo. Check for changed tasks.") : nil
            ),
            undo: {
                guard !pending else { return }
                pending = true
                Task {
                    defer { pending = false }
                    do { try await CaptureBatchUndo.undo(receipt.id) }
                    catch { failed = true }
                }
            },
            onDismiss: { DurableReceiptStore.shared.remove(receipt.id) }
        )
        .disabled(pending)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .task(id: receipt.id) {
            do {
                try await Task.sleep(for: .seconds(max(0, receipt.expiresAt.timeIntervalSinceNow)))
                if !Task.isCancelled { DurableReceiptStore.shared.remove(receipt.id) }
            } catch {}
        }
    }
}
