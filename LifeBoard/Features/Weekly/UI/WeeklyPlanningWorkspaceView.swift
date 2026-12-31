import SwiftUI

/// One line of "here is what just happened", with its own identity.
///
/// Identity rather than message text: two identical consecutive receipts used to
/// cancel each other's dismissal timer.
struct WorkspaceReceipt: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let undoToken: WeeklyWorkspaceUndoToken?
}

/// What the review saved on its way here.
struct WeeklyWorkspaceReviewHandoff {
    let receiptText: String
    /// Puts the review and its moves back and leaves the workspace.
    let undo: @MainActor () async -> Bool
    let onPlanned: @MainActor (_ placed: Int) -> Void
}

/// "This week" — one surface for placing work across the days of a week.
///
/// Replaces both halves of a split that made weekly planning impossible: a Week
/// tab with seven day cards you could not put anything into, and a four-step
/// wizard that sorted tasks into `thisWeek`/`nextWeek`/`later` and never knew
/// what a Wednesday was.
///
/// The ribbon sits in the *middle* of the screen rather than the top. It is the
/// day selector, the drop target and the load gauge all at once, so it and the
/// tray rows that feed it both have to fall under the thumb. A ribbon at the top
/// puts the two halves of every single interaction at opposite ends of the
/// phone, which is what makes a placement flow feel like work.
///
/// Nothing here stages. Every placement is written immediately through
/// `PlanStore`'s receipt path and is one Undo away, so there is no draft to
/// recover, no commit to forget, and no state where a task exists but its
/// placement does not.
struct WeeklyPlanningWorkspaceView: View {
    @Bindable var store: PlanStore
    /// The first day of the week being planned; nil plans the week in progress.
    let plannedWeekStart: Date?
    /// Set when the week's review led here, for its receipt and Undo.
    let review: WeeklyWorkspaceReviewHandoff?
    var onClose: (() -> Void)?

    @Environment(\.moveTasks) private var moveTasks
    @Environment(\.weeklyFlow) private var weeklyFlow
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.lifeBoardAtmosphereSnapshot) private var atmosphereSnapshot
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State var lane: WeeklyWorkspaceLane = .inbox
    @State var composerText = ""
    @State var selection: Set<UUID> = []
    @State var isSelecting = false
    @State var showsBriefing: Bool
    @State private var showsIntention = false
    @State private var showsSoftDays = false
    @State var receipt: WorkspaceReceipt?
    @State var receiptDismissal: Task<Void, Never>?
    @State private var dayChangeTrigger = 0
    @State var pulsedDay: PlanningDay?
    @State var pulseDismissal: Task<Void, Never>?
    @State var meetingOverrides: [String: WeeklyMeetingIntent] = [:]
    @State var shelfDetent: WeeklyWorkspaceShelfDetent = .medium
    @State var shelfDragOffset: CGFloat = 0
    @State private var traySearch = ""
    @State var showsCompletion = false
    @State private var calendarHandoff: CalendarEventHandoff?
    @State var sessionSummary = WeeklyWorkspaceSessionSummary()
    @State var motionEvent: WeeklyWorkspaceMotionEvent = .workspaceEntered
    @State var landingTrigger = 0
    @State var triageTrigger = 0
    @State var completionTrigger = 0
    @State var ribbonRefractStrength = 0.0
    @State var placements = WeeklyPlacementLog()
    @State var movingTaskIDs: [UUID] = []
    @State var showsMove = false
    @State var pendingPlacements: [UUID: PlanningDay] = [:]
    @State var pendingMutationIDs: Set<UUID> = []
    @State var composerRetryIDs: [String: UUID] = [:]
    @State private var hoveredTaskID: UUID?
    @State var dropHoverTask: Task<Void, Never>?
    @State private var targetedDay: PlanningDay?
    @State var mutationCoordinator = WeeklyWorkspaceMutationCoordinator()
    @FocusState var composerFocused: Bool
    @Namespace private var placementNamespace
    // A task can be visible in both panes. Sharing the source frame moves
    // the day row into the clipped tray, leaving an empty row on the board.
    @Namespace private var sidebarNamespace
    /// The weekly plan's own focus statement and outcomes.
    ///
    /// Reuses `WeeklyPlannerViewModel` rather than reimplementing the weekly
    /// plan's persistence. What the wizard actually owned that was worth keeping
    /// was this model, not its four steps — so the steps go and the model stays.
    @StateObject private var intention: WeeklyPlannerViewModel

    let decisions = WeeklyMeetingDecisionStore()

    init(
        store: PlanStore,
        entry: WeeklyPlanningEntry,
        plannedWeekStart: Date? = nil,
        review: WeeklyWorkspaceReviewHandoff? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.store = store
        self.plannedWeekStart = plannedWeekStart
        self.review = review
        self.onClose = onClose
        _showsBriefing = State(initialValue: entry == .overdue)
        _lane = State(initialValue: entry == .overdue ? .overdue : .inbox)
        _intention = StateObject(
            wrappedValue: CompositionRoot.shared.makeWeeklyPlannerViewModel(referenceDate: plannedWeekStart ?? Date())
        )
    }

    var body: some View {
        GeometryReader { geometry in
            Group {
                if usesWideWeekBoard(width: geometry.size.width) {
                    wideWeekLayout
                } else if usesSideBySideLayout {
                    focusedPadLayout
                } else {
                    phoneLayout(availableHeight: geometry.size.height)
                }
            }
        }
        // Paper grain belongs to the canvas plane only. Applying a layer effect
        // to the whole workspace asks Metal to flatten seven columns, text,
        // controls and scrolling content into one oversized render surface; on
        // iPad that can fail to present while the accessibility tree remains
        // alive. Keeping it behind content is both cheaper and guarantees the
        // shader can never soften type or controls.
        .background {
            Color(SemanticColorTokens.foundationCanvas)
                .ignoresSafeArea()
                .lifeboardPaperGrain(intensity: 0.18)
        }
        .navigationTitle(weekTitle)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("plan.week.workspace")
        .toolbar {
            if onClose != nil {
                ToolbarItem(placement: .confirmationAction) {
                    // Not a Save. Everything on this screen is already written;
                    // this ends the ritual and says what the week now looks
                    // like. A commit button here would imply the placements
                    // were provisional, which they never were.
                    Button("Done") {
                        showsCompletion = true
                    }
                    .accessibilityHint(ritualSummary)
                    .accessibilityIdentifier("plan.week.workspace.done")
                }
            }
        }
        .overlay(alignment: .bottom) { receiptToast }
        // Arrivals, replacements, and the timed fold all move through the
        // same gated role; the toast used to pop in and out.
        .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: receipt?.id)
        // Moving between days is the workspace's main navigation act and it had
        // no transition of its own; the board simply swapped contents.
        .lifeboardDaypartCrossDissolve(
            trigger: dayChangeTrigger,
            daypart: atmosphereSnapshot.semanticDaypart
        )
        .onChange(of: store.selectedDay) { _, _ in dayChangeTrigger &+= 1 }
        .sheet(isPresented: $showsBriefing) { briefingSheet }
        .sheet(isPresented: $showsCompletion) { completionSheet }
        .sheet(item: $calendarHandoff) { handoff in
            EventKitEventDetailView(
                eventID: handoff.eventID,
                onDismiss: { calendarHandoff = nil }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Color(SemanticColorTokens.foundationCanvas))
        }
        .task {
            meetingOverrides = decisions.intents(weekStart: weekStart)
            decisions.prune()
            if intention.hasLoadedInitialData == false { intention.load() }
            motionEvent = .workspaceEntered
            if let review { show(review.receiptText, undoToken: .review) }
        }
        .onChange(of: intention.hasLoadedInitialData) { _, loaded in
            if loaded { Task { await carryFocus() } }
        }
        .moveSheet(taskIDs: movingTaskIDs, isPresented: $showsMove) { result in
            Task { await adoptMove(result) }
        }
    }

    // MARK: Layout decisions

    /// iPad and Catalyst get the Todoist arrangement — a persistent source pane
    /// beside the week. At accessibility sizes the columns cannot hold readable
    /// rows, so the phone layout is used at any width.
    private var usesSideBySideLayout: Bool {
        horizontalSizeClass == .regular && dynamicTypeSize.isAccessibilitySize == false
    }

    private func usesWideWeekBoard(width: CGFloat) -> Bool {
        usesSideBySideLayout && width >= 1_100
    }

    private var focusedPadLayout: some View {
        HStack(alignment: .top, spacing: 0) {
            tray
                .frame(width: 280)
            WeeklyWorkspaceVerticalHairline()
            VStack(spacing: 0) {
                header
                ribbon
                dayLane
            }
        }
    }

    private var wideWeekLayout: some View {
        HStack(alignment: .top, spacing: 0) {
            tray
                .frame(width: 280)
            WeeklyWorkspaceVerticalHairline()
            VStack(spacing: 0) {
                header
                // The day lane — and with it the only composer — is not part of
                // the wide board, so each column's "Add" used to focus a field
                // that was not on screen. The composer rides above the board and
                // writes to the selected day, the day "Add" just selected.
                WeeklyWorkspaceComposer(
                    store: store,
                    composerText: $composerText,
                    composerFocused: $composerFocused,
                    onCommit: { Task { await commitComposer() } }
                )
                .padding(.horizontal, 12)
                .padding(.top, 8)
                wideWeekBoard
            }
        }
        .accessibilityIdentifier("plan.week.workspace.wideBoardLayout")
    }

    private func phoneLayout(availableHeight: CGFloat) -> some View {
        let maximum = max(210, min(CGFloat(WeeklyWorkspaceShelfDetent.expanded.height), availableHeight * 0.58))
        let target = min(maximum, CGFloat(shelfDetent.height) + shelfDragOffset)
        return VStack(spacing: 0) {
            header
            dayLane
            ribbon
            tray
                .frame(height: max(154, target))
                .animation(
                    LifeBoardAnimation.animationsDisabled(reduceMotion: reduceMotion)
                        ? nil
                        : LifeBoardAnimation.directManipulation,
                    value: shelfDetent
                )
        }
    }

    // MARK: Header

    private var header: some View {
        WeeklyWorkspaceHeader(
            store: store,
            intention: intention,
            showsBriefing: $showsBriefing,
            showsIntention: $showsIntention
        )
    }

    // MARK: Ribbon

    private var ribbon: some View {
        WeeklyWorkspaceRibbon(
            store: store,
            meetingOverrides: meetingOverrides,
            pendingPlacements: pendingPlacements,
            pulsedDay: pulsedDay,
            refractStrength: ribbonRefractStrength,
            showsSoftDays: $showsSoftDays,
            onSelect: { select($0) },
            onPlace: { ids, day in Task { await place(ids, on: day) } },
            onDropHover: { day, targeted in updateDropHover(day: day, isTargeted: targeted) }
        )
    }

    // MARK: Wide week board

    private var wideWeekBoard: some View {
        WeeklyWorkspaceWideBoard(
            store: store,
            meetingOverrides: meetingOverrides,
            pendingPlacements: pendingPlacements,
            namespace: placementNamespace,
            targetedDay: $targetedDay,
            calendarHandoff: $calendarHandoff,
            composerFocused: $composerFocused,
            onSelect: { select($0) },
            onPlace: { ids, day in Task { await place(ids, on: day) } },
            onUnplace: { task in Task { await unplace(task) } },
            onMove: requestMove,
            onDropHover: { day, targeted in updateDropHover(day: day, isTargeted: targeted) },
            onChooseMeetingIntent: { intent, meeting in chooseMeetingIntent(intent, for: meeting) }
        )
    }

    // MARK: Day lane

    private var dayLane: some View {
        WeeklyWorkspaceDayLane(
            store: store,
            meetingOverrides: meetingOverrides,
            pendingPlacements: pendingPlacements,
            pendingMutationIDs: pendingMutationIDs,
            landingTrigger: landingTrigger,
            namespace: placementNamespace,
            hoveredTaskID: $hoveredTaskID,
            composerText: $composerText,
            calendarHandoff: $calendarHandoff,
            composerFocused: $composerFocused,
            onPlace: { ids, day in Task { await place(ids, on: day) } },
            onDropBefore: { dropped, target in Task { await drop(dropped, before: target) } },
            onNudge: { task, offset in Task { await nudge(task, by: offset) } },
            onTimeBox: { task in Task { await timeBox(task) } },
            onUnplace: { task in Task { await unplace(task) } },
            onMove: requestMove,
            onCommitComposer: { Task { await commitComposer() } },
            onChooseMeetingIntent: { intent, meeting in chooseMeetingIntent(intent, for: meeting) }
        )
    }

    // MARK: Tray

    private var tray: some View {
        WeeklyWorkspaceTray(
            store: store,
            pendingPlacements: pendingPlacements,
            pendingMutationIDs: pendingMutationIDs,
            usesSideBySideLayout: usesSideBySideLayout,
            triageTrigger: triageTrigger,
            namespace: usesSideBySideLayout ? sidebarNamespace : placementNamespace,
            lane: $lane,
            traySearch: $traySearch,
            shelfDetent: $shelfDetent,
            isSelecting: $isSelecting,
            selection: $selection,
            onPlace: { ids, day in Task { await place(ids, on: day) } },
            onReleaseToSomeday: { ids in Task { await releaseToSomeday(ids) } },
            onMove: requestMove,
            onShelfDrag: { shelfDragOffset = $0 },
            onShelfSettle: { settleShelf(travel: $0) }
        )
    }

    // MARK: Briefing

    private var briefingSheet: some View {
        WeeklyWorkspaceBriefingSheet(
            briefing: briefing,
            showsBriefing: $showsBriefing,
            onReleaseAll: { Task { await releaseOverdue() } },
            lane: $lane,
            onSpread: { Task { await spreadOverdue() } }
        )
    }

    private var completionSheet: some View {
        WeeklyWorkspaceCompletionSheet(
            title: WeeklyFlow.planReceipt(placed: placements.placed),
            summary: ritualSummary,
            completionTrigger: completionTrigger,
            showsCompletion: $showsCompletion,
            onFinish: { finishPlanning() },
            onUndo: undoPlanAction
        )
    }

    private var receiptToast: some View {
        WeeklyWorkspaceReceiptToast(
            receipt: receipt,
            onUndo: { token in Task { await undo(token) } },
            onDismiss: {
                receiptDismissal?.cancel()
                receipt = nil
            }
        )
    }

    // MARK: Moving and the week's focus

    /// Nil where the shell has not wired moving, which hides "Move…".
    private var requestMove: ((Set<UUID>) -> Void)? {
        guard moveTasks != nil else { return nil }
        return { ids in
            movingTaskIDs = ids.sorted { $0.uuidString < $1.uuidString }
            showsMove = ids.isEmpty == false
        }
    }

    private var undoPlanAction: (() -> Void)? {
        guard placements.isEmpty == false else { return nil }
        return { Task { await undoPlan() } }
    }

    /// A week with no focus of its own shows the one its review was given.
    private func carryFocus() async {
        guard intention.trimmedFocusStatement.isEmpty, let weeklyFlow else { return }
        let start = intention.weekStartDate
        let weeks = WeeklyFlowWeeks.planning(from: start, calendar: store.workspaceCalendar)
        guard let carried = try? await weeklyFlow.repository.focus(for: weeks),
              intention.trimmedFocusStatement.isEmpty else { return }
        intention.focusStatement = carried
    }

    // MARK: Formatting

    var weekStart: Date { WeeklyWorkspaceSectionCopy.weekStart(store: store) }
}
