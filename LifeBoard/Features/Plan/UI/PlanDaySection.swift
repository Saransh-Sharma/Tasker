import SwiftUI
import UIKit

/// The `day` lens of `PlanRootView`.
///
/// Composed of one decision card, a presentation control, either the canvas or
/// the agenda, and the planned/unscheduled lists. Every piece of state stays
/// owned by the root and arrives as a `@Binding`, so switching lenses does not
/// reset it.
struct PlanDaySection: View {
    let store: PlanStore
    let lens: PlanLens
    @Binding var dayPresentation: PlanDayPresentation
    @Binding var scheduleGrouping: PlanScheduleGrouping
    @Binding var showsBlockComposer: Bool
    @Binding var showsWorkingHours: Bool
    @Binding var selectedTaskIDs: Set<UUID>
    @Binding var pendingBacklogDeletionTaskIDs: Set<UUID>
    @Binding var showsBacklogDeletionConfirmation: Bool
    @Binding var pendingFocusSetup: FocusSetupContext?
    @Binding var pendingFocusEndOutcome: FocusCompletionOutcome?
    @Binding var focusReflectionEnergy: Int
    @Binding var focusReflectionNote: String
    let onAskEva: () -> Void
    let onMakeItFit: () -> Void
    let onOpenTask: (UUID) -> Void
    let onOpenOverdueRescue: (OverdueRescueLaunchContext) -> Void
    /// What sits beside the day on a wide window; nil on iPhone.
    let sidePane: PlanSidePane?
    let paneSelection: PlanPaneSelection
    let taskPane: (@MainActor (UUID) -> AnyView)?
    let onOpenFullTask: (UUID) -> Void
    @FocusState.Binding var focusedTaskID: UUID?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.homeStartFocus) private var startFocusNow
    @State private var canvasDrag = PlanCanvasDrag()
    @State private var showsUnscheduled = false

    var body: some View {
        HStack(alignment: .top, spacing: PlanPaneLayout.spacing) {
            mainPane
                .frame(maxWidth: .infinity, alignment: .top)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(sidePane == nil ? "" : String(localized: "Day"))
            if let sidePane, let snapshot = store.sizedDaySnapshot { side(sidePane, snapshot) }
        }
        // Shared, so a row dragged from the side pane draws its real length.
        .environment(canvasDrag)
        .planProposalPreview(store: store, isCanvas: effectiveDayPresentation == .canvas)
    }

    /// Beside a pane the root stops scrolling, so the agenda scrolls itself.
    @ViewBuilder
    private var mainPane: some View {
        if sidePane != nil, effectiveDayPresentation != .canvas {
            ScrollView { dayContent.padding(.bottom, 40) }
        } else {
            dayContent
        }
    }

    private var dayContent: some View {
        // Restated from the root's `LazyVStack(spacing: 16)`; see the `-Onone`
        // note at the foot of `PlanRootView.swift` for why these
        // children live behind a struct at all.
        VStack(spacing: 12) {
            if store.isLoading && store.daySnapshot == nil {
                if store.loadingTasks.isEmpty {
                    StatusSurface(state: .loading, title: String(localized: "Loading…"), message: "")
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(store.loadingTasks.prefix(5)) { task in
                            Text(task.title).lifeboardFont(.body).frame(minHeight: 44)
                        }
                        ProgressView().accessibilityLabel("Loading plan")
                    }
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color.lifeboard(.bgElevated), in: RoundedRectangle(cornerRadius: Radius.card))
                }
            } else if let errorMessage = store.errorMessage, store.daySnapshot == nil {
                StatusSurface(
                    state: .recoverableError,
                    title: String(localized: "Couldn’t load plan"),
                    message: errorMessage,
                    actionTitle: String(localized: "Try again"),
                    action: { Task { await store.load() } }
                )
            } else if let snapshot = store.sizedDaySnapshot {
                if effectiveDayPresentation == .canvas {
                    decisionLine(snapshot)
                        .zIndex(1)
                        // The line folds away (or changes) as its decision is made,
                        // instead of vanishing between two frames: a rescue decided,
                        // a preview staged or applied, a repair answered.
                        .animation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion), value: PlanRescuePool.count(store.tasks))
                        .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: store.pendingScenario?.id)
                        .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: needsNewTime.count)
                        .onChange(of: PlanRescuePool.count(store.tasks)) { previous, current in
                            if previous > 0, current == 0 {
                                AccessibilityNotification.Announcement("All sorted").post()
                            }
                        }
                } else {
                    decisionSlot(snapshot)
                        .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: store.pendingScenario?.id)
                        .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: needsNewTime.count)
                    PlanCalendarStateSection(store: store, snapshot: snapshot)
                }

                // Under the decision it answers, above the day it changed: a
                // bottom inset here sits behind the floating composer.
                PlanReceiptRow(store: store, identifier: "plan.day.receipt")

                if effectiveDayPresentation == .canvas {
                    // The drawer floats over the canvas's lower edge rather than
                    // sitting under it, so opening it never reflows the day.
                    // One list for the chips, the tray and the pane, so their
                    // counts agree however many chips fit.
                    let anytime = anytimeToday(snapshot)
                    // The compact shelf opens the same tray. There is no
                    // second collapsed handle when the shelf is visible.
                    let showsShelf = !anytime.isEmpty && (sidePane != nil || !showsUnscheduled)
                    if showsShelf {
                        PlanAnytimeChips(tasks: anytime, onOpenTask: onOpenTask) {
                            showUnscheduled()
                        }
                    }
                    if snapshot.blocks.isEmpty, snapshot.commitments.isEmpty, snapshot.plannedTasks.isEmpty {
                        Button {
                            showsBlockComposer = true
                        } label: {
                            Label("Add time block", systemImage: "plus.circle")
                                .lifeboardFont(.support)
                                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
                        .accessibilityIdentifier("plan.canvas.openDay")
                    }
                    ZStack(alignment: .bottom) {
                        VStack(spacing: 0) {
                            PlanDayTimeCanvas(
                                snapshot: snapshot,
                                taskForID: store.task(for:),
                                createBlock: { title, start, duration, taskID in
                                    Task {
                                        await store.createBlock(title: title, start: start, duration: duration, taskID: taskID, showsReceipt: true)
                                        if store.errorMessage == nil { Haptic.commit.play() }
                                    }
                                },
                                addBlock: store.addBlockInOpenTime,
                                moveBlock: { block, minutes in await store.moveBlock(block, minutesDelta: minutes) },
                                resizeBlock: { block, minutes in Task { await store.resizeBlock(block, minutesDelta: minutes) } },
                                resizeBlockEdges: { block, start, end in
                                    await store.resizeBlockEdges(block, startMinutesDelta: start, endMinutesDelta: end)
                                },
                                splitBlock: { block in Task { await store.splitBlock(block) } },
                                deleteBlock: { block in Task { await store.deleteBlock(block) } },
                                startFocus: startFocus,
                                onOpenTask: onOpenTask,
                                changeDay: { delta in Task { await store.moveSelection(by: delta) } },
                                pastFocus: store.pastFocus.blocks(on: snapshot.day)
                            )
                            .contentShape(Rectangle())
                            .clipped()
                            if sidePane == nil, !showsShelf, PlanDrawerGeometry.isVisible(anytimeCount: anytime.count, unscheduledCount: snapshot.unscheduledTasks.count) {
                                Color.clear.frame(height: PlanDrawerGeometry.lipHeight + 8)
                            }
                        }
                        if sidePane == nil, !showsShelf {
                            PlanUnscheduledDrawer(
                                isExpanded: $showsUnscheduled,
                                anytime: anytime,
                                unscheduled: snapshot.unscheduledTasks,
                                placement: { placement(of: $0, in: snapshot) },
                                onPlace: { place($0) },
                                row: { taskCard($0) }
                            )
                        }
                    }
                } else {
                    PlanScheduleSection(
                        store: store,
                        snapshot: snapshot,
                        scheduleGrouping: $scheduleGrouping,
                        showsBlockComposer: $showsBlockComposer,
                        pendingFocusSetup: $pendingFocusSetup,
                        onOpenTask: onOpenTask
                    )
                }

                if effectiveDayPresentation != .canvas {
                    PlanSectionHeader(
                        "Planned tasks",
                        systemImage: "checklist",
                        count: snapshot.plannedTasks.isEmpty ? nil : snapshot.plannedTasks.count
                    )
                    if snapshot.plannedTasks.isEmpty {
                        // Rescue only when there is something to rescue: an
                        // open day with nothing overdue used to lead into an
                        // empty deck.
                        if PlanRescuePool.count(store.tasks) > 0 {
                            PlanOpenDayRescueCard(store: store, onOpenOverdueRescue: onOpenOverdueRescue)
                        } else {
                            PlanEmptyCard(
                                title: String(localized: "Nothing planned"),
                                detail: nil,
                                symbol: "sun.max",
                                actionTitle: String(localized: "Add time block"),
                                actionIdentifier: "plan.day.empty.addBlock",
                                action: { showsBlockComposer = true }
                            )
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("plan.day.empty")
                        }
                    } else {
                        ForEach(snapshot.plannedTasks) { taskCard($0) }
                    }
                    // A header over nothing is a heading VoiceOver announces and a
                    // line the eye has to skip.
                    if sidePane == nil, snapshot.unscheduledTasks.isEmpty == false {
                        PlanSectionHeader("Unscheduled", systemImage: "tray", count: snapshot.unscheduledTasks.count)
                        ForEach(snapshot.unscheduledTasks) { taskCard($0) }
                    }
                }
            }
        }
        // The receipt rises in and settles rather than cutting in.
        .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: store.receipt)
    }
}

extension PlanDaySection {
    @ViewBuilder
    private func side(_ pane: PlanSidePane, _ snapshot: PlanDaySnapshot) -> some View {
        if case .task(let id) = pane, let taskPane {
            PlanTaskPane(taskID: id, selection: paneSelection, editor: taskPane, onOpenFull: onOpenFullTask)
        } else {
            PlanUnscheduledPane(
                // The agenda lists these under its planned tasks.
                anytime: effectiveDayPresentation == .canvas ? anytimeToday(snapshot) : [],
                unscheduled: snapshot.unscheduledTasks,
                selection: paneSelection,
                focusedTaskID: $focusedTaskID,
                placement: { placement(of: $0, in: snapshot) },
                onPlace: { place($0) },
                row: { taskCard($0) }
            )
        }
    }

    /// "+4" beside the chips: the list is a pane on a wide window, else the drawer.
    private func showUnscheduled() {
        guard sidePane == nil else { return paneSelection.close() }
        withAnimation(InteractionMotion.dragRelease(reduceMotion: reduceMotion)) { showsUnscheduled = true }
    }

    private func placement(of task: PlanningTaskSummary, in snapshot: PlanDaySnapshot) -> TaskFreeWindowCandidate? {
        snapshot.fitsNextCandidates.first { $0.taskID == task.id }
    }

    private func place(_ candidate: TaskFreeWindowCandidate) {
        Task {
            await store.createBlock(
                title: candidate.taskTitle,
                start: candidate.startAt(notBefore: Date()),
                duration: candidate.estimate,
                taskID: candidate.taskID,
                showsReceipt: true
            )
            if store.errorMessage == nil { Haptic.settle.play() }
        }
    }

    /// One decision at a time.
    ///
    /// These five could all render at once — an active focus session, a
    /// reflection waiting to be filed, a staged scenario, drifted work, and an
    /// overloaded capacity budget — giving Plan five competing prominent cards,
    /// several with their own primary button. Ordered by what is most immediate
    /// to the person rather than by what is most interesting to the app, the
    /// same shape `rebuildHero` already uses on Home.
    ///
    /// Nothing is lost by not drawing: capacity still reads in the header, the
    /// staged scenario stays staged, and drifted work is still listed below.
    /// Only the *ask* is deferred.
    @ViewBuilder
    private func decisionSlot(_ snapshot: PlanDaySnapshot) -> some View {
        if let session = store.activeFocusSession {
            PlanActiveFocusCard(
                store: store,
                session: session,
                pendingFocusEndOutcome: $pendingFocusEndOutcome
            )
        } else if let receipt = store.pendingFocusReflection {
            PlanFocusReflectionCard(
                store: store,
                receipt: receipt,
                focusReflectionEnergy: $focusReflectionEnergy,
                focusReflectionNote: $focusReflectionNote
            )
        } else if store.pendingScenario != nil {
            PlanMinimumViableDayCard(store: store)
        } else if needsNewTime.isEmpty == false {
            VStack(spacing: 12) {
                PlanRepairDeck(proposals: needsNewTime, snapshot: snapshot) { action, proposal in
                    Haptic.pick.play()
                    if action == .askEva {
                        onAskEva()
                    } else if let proposal {
                        store.previewRepair(proposal, action: action)
                    }
                }
                makeItFitEntry(for: snapshot)
            }
        } else {
            // Always drawn once the other four are quiet, overloaded or not:
            // the capacity card holds the only entry to the working-hours
            // composer, so hiding it on a calm day would strand the editor for
            // the very inputs capacity is computed from.
            PlanCapacityCard(
                capacity: snapshot.capacity,
                showsWorkingHours: $showsWorkingHours,
                onMakeItFit: isToday(snapshot.day) ? onMakeItFit : nil
            )
        }
    }

    /// The canvas layout's decision slot: the same five occupants as
    /// `decisionSlot`, folded to one line so the day stays above the fold.
    @ViewBuilder
    private func decisionLine(_ snapshot: PlanDaySnapshot) -> some View {
        let kind = PlanDecisionLineKind.resolve(
            hasActiveFocus: store.activeFocusSession != nil,
            hasPendingReflection: store.pendingFocusReflection != nil,
            hasStagedScenario: store.pendingScenario != nil,
            repairCount: needsNewTime.count,
            isOverCapacityToday: V2FeatureFlags.evaMakeItFitTodayV1Enabled
                && isToday(snapshot.day)
                && snapshot.capacity.overloadDuration > 0,
            calendarNotRequested: false,
            rescueCount: isToday(snapshot.day) ? PlanRescuePool.count(store.tasks) : 0
        )
        switch kind {
        case .activeFocus:
            if let session = store.activeFocusSession {
                let isTimeUp = session.isTimeUp(companion: store.focusCompanion)
                let activeTitle = session.state == .paused ? String(localized: "Focus paused") : String(localized: "Focus in progress")
                PlanDecisionLine(
                    title: (isTimeUp ? session.timeUpSummary : activeTitle) + focusSuffix(session),
                    systemImage: isTimeUp ? "checkmark.circle.fill" : session.state == .paused ? "pause.circle.fill" : "timer",
                    actionTitle: "Controls"
                ) {
                    PlanActiveFocusCard(store: store, session: session, pendingFocusEndOutcome: $pendingFocusEndOutcome)
                }
            }
        case .focusReflection:
            if let receipt = store.pendingFocusReflection {
                PlanDecisionLine(title: String(localized: "Focus done"), systemImage: "sparkles", actionTitle: String(localized: "Reflect")) {
                    PlanFocusReflectionCard(
                        store: store,
                        receipt: receipt,
                        focusReflectionEnergy: $focusReflectionEnergy,
                        focusReflectionNote: $focusReflectionNote
                    )
                }
            }
        case .stagedScenario:
            // The preview is its own decision; it needs no collapsed line
            // (this used to pass empty title, symbol and action strings).
            PlanMinimumViableDayCard(store: store)
                .transition(.opacity.combined(with: .move(edge: .top)))
        case .repair:
            PlanDecisionLine(
                title: PlanDecisionLineKind.repairTitle(needsNewTime, in: snapshot),
                systemImage: "arrow.triangle.2.circlepath",
                actionTitle: "Review"
            ) {
                VStack(spacing: 12) {
                    PlanRepairDeck(proposals: needsNewTime, snapshot: snapshot) { action, proposal in
                        Haptic.pick.play()
                        if action == .askEva {
                            onAskEva()
                        } else if let proposal {
                            store.previewRepair(proposal, action: action)
                        }
                    }
                    // Over capacity, the header holds this action.
                    if snapshot.capacity.overloadDuration == 0 { makeItFitEntry(for: snapshot) }
                }
            }
        case .overCapacity:
            // The header already says how far over and offers Make it fit, so
            // the slot is free for work from earlier days.
            let count = PlanRescuePool.count(store.tasks)
            if count > 0 { rescueLine(count) }
        case .rescue(let count):
            rescueLine(count)
        case .calendarPrompt:
            // Calendar setup lives under More, leaving this lane for today's work.
            EmptyView()
        case .none:
            if store.canSuggestFocus, isToday(snapshot.day), !snapshot.plannedTasks.isEmpty {
                FeatureHintRow(location: .focus)
            }
        }
    }

    private func rescueLine(_ count: Int) -> some View {
        PlanDecisionLine(
            title: count == 1
                ? String(localized: "1 task from earlier")
                : String(localized: "\(count) tasks from earlier"),
            systemImage: "arrow.uturn.forward.circle",
            actionTitle: "Rescue",
            actionIdentifier: "plan.day.openRescue",
            action: { PlanOpenDayRescueCard.open(store: store, onOpenOverdueRescue: onOpenOverdueRescue) }
        ) { EmptyView() }
    }

    private var needsNewTime: [PlanRepairProposal] {
        PlanDecisionLineKind.needsNewTime(store.repairProposals)
    }

    /// A block with a task starts at once, as Home's Now card does. A block
    /// without one still asks what the session is for.
    private func startFocus(_ block: InternalTimeBlock) {
        if let taskID = block.taskID, let startFocusNow {
            Task { _ = await startFocusNow.start(taskID, PlanQuickFocus.hint(for: block)) }
        } else {
            pendingFocusSetup = PlanQuickFocus.setup(for: block)
        }
    }

    private func anytimeToday(_ snapshot: PlanDaySnapshot) -> [PlanningTaskSummary] {
        PlanAnytimeRow.tasks(from: snapshot)
    }

    private func focusSuffix(_ session: FocusSessionV2) -> String {
        guard let taskID = session.taskID, let title = store.task(for: taskID)?.title else { return "" }
        return " · \(title)"
    }

    @ViewBuilder
    private func makeItFitEntry(for snapshot: PlanDaySnapshot) -> some View {
        if V2FeatureFlags.evaMakeItFitTodayV1Enabled, isToday(snapshot.day) {
            Button(action: onMakeItFit) {
                Label(
                    snapshot.capacity.overloadDuration > 0 ? "Make today fit" : "Adjust today",
                    systemImage: "arrow.left.and.right.circle.fill"
                )
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.lifeBoardChip)
            .accessibilityHint("Opens a preview first")
            .accessibilityIdentifier("plan.repair.makeItFit")
        }
    }

    private func isToday(_ day: PlanningDay) -> Bool {
        guard let date = day.startDate(calendar: .current) else { return false }
        return Calendar.current.isDateInToday(date)
    }

    private var requiresAgendaPresentation: Bool {
        // Reduce Motion is not on this list: it changes how the canvas moves, not
        // whether it can be operated, so it keeps the timeline.
        voiceOverEnabled || dynamicTypeSize.isAccessibilitySize
    }

    private var effectiveDayPresentation: PlanDayPresentation {
        requiresAgendaPresentation ? .agenda : dayPresentation
    }

    private func taskCard(_ task: PlanningTaskSummary) -> some View {
        PlanTaskCard(
            store: store,
            task: task,
            lens: lens,
            selectedTaskIDs: $selectedTaskIDs,
            pendingBacklogDeletionTaskIDs: $pendingBacklogDeletionTaskIDs,
            showsBacklogDeletionConfirmation: $showsBacklogDeletionConfirmation,
            pendingFocusSetup: $pendingFocusSetup,
            onOpenTask: onOpenTask
        )
    }
}

/// Shown in place of the planned list when a day has nothing on it: the entry
/// point into Overdue Rescue.
struct PlanOpenDayRescueCard: View {
    let store: PlanStore
    let onOpenOverdueRescue: (OverdueRescueLaunchContext) -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(decorative: AtmosphereDescriptor.descriptor(for: .midday).celestialAsset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 58, height: 58)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Nothing planned")
                        .font(.headline)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    Text(PlanRescuePool.count(store.tasks) == 1
                         ? String(localized: "1 task from earlier")
                         : String(localized: "\(PlanRescuePool.count(store.tasks)) tasks from earlier"))
                        .font(.caption)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 12)
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
            .foundationClayCard()
        }
        .buttonStyle(.plain)
        .scaleOnPress()
        .hoverEffect(.highlight)
        .accessibilityIdentifier("plan.day.openRescue")
        .accessibilityLabel("Rescue tasks from earlier")
        .accessibilityHint("Opens Rescue")
    }

    private func open() {
        Self.open(store: store, onOpenOverdueRescue: onOpenOverdueRescue)
    }

    static func open(store: PlanStore, onOpenOverdueRescue: (OverdueRescueLaunchContext) -> Void) {
        let metadataByTaskID = Dictionary(uniqueKeysWithValues: store.tasks.map { ($0.id, $0.metadata) })
        let context = OverdueRescueLaunchContext.plan(
            selectedDay: store.selectedDay,
            planningMetadataByTaskID: metadataByTaskID
        )
        onOpenOverdueRescue(context)
        Haptic.pick.play()
    }
}


/// Unscheduled work, kept under the canvas instead of below it.
///
/// Collapsed it is one line naming what is waiting; pulled up it lists every
/// item (no `prefix(8)`), each draggable onto the canvas and each with a
/// Place button, the non-gesture way to do the same thing. It stops at about
/// 40% of the screen so the canvas it feeds stays visible as a drop target.
/// Mechanics mirror `WeeklyWorkspaceShelfHandle` (the same handle, travel
/// threshold, spring, and haptic) without extracting it; see the plan note.
struct PlanUnscheduledDrawer<Row: View>: View {
    @Binding var isExpanded: Bool
    let anytime: [PlanningTaskSummary]
    let unscheduled: [PlanningTaskSummary]
    let placement: (PlanningTaskSummary) -> TaskFreeWindowCandidate?
    let onPlace: (TaskFreeWindowCandidate) -> Void
    @ViewBuilder let row: (PlanningTaskSummary) -> Row
    @State private var pull: CGFloat = 0
    /// Where the drawer's bottom edge sits in the window — the height it can
    /// grow into. `UIScreen` was the whole display, not a Split View pane or a
    /// Mac window.
    @State private var availableHeight: CGFloat = 800
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if PlanDrawerGeometry.isVisible(anytimeCount: anytime.count, unscheduledCount: unscheduled.count) {
            VStack(alignment: .leading, spacing: 0) {
                handle
                if isExpanded {
                    ScrollView {
                        PlanUnscheduledRows(
                            anytime: anytime,
                            unscheduled: unscheduled,
                            placement: placement,
                            onPlace: onPlace,
                            row: row
                        )
                        .padding(16)
                    }
                    .frame(height: max(96, PlanDrawerGeometry.expandedHeight(
                        itemCount: anytime.count + unscheduled.count,
                        screenHeight: availableHeight
                    ) + pull))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { maxY in
                if maxY > 0 { availableHeight = maxY }
            }
            .accessibilityIdentifier("plan.day.unscheduled.drawer")
        }
    }

    private var summary: String {
        PlanDrawerGeometry.summary(anytimeCount: anytime.count, unscheduledCount: unscheduled.count)
    }

    private var handle: some View {
        VStack(spacing: 4) {
            Capsule()
                .fill(Color(SemanticColorTokens.inkTertiary).opacity(0.34))
                .frame(width: 36, height: 4)
            HStack(spacing: 8) {
                Text(summary)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                Spacer(minLength: 8)
                Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                    .lifeboardFont(.caption2)
                    .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: PlanDrawerGeometry.lipHeight)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    guard isExpanded else { return }
                    pull = RubberBand.offset(-value.translation.height, limit: 40)
                }
                .onEnded { value in settle(travel: -value.predictedEndTranslation.height) }
        )
        .onTapGesture { settle(travel: isExpanded ? -120 : 120) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(isExpanded ? "Hides unscheduled tasks" : "Shows unscheduled tasks")
        .accessibilityAction { settle(travel: isExpanded ? -120 : 120) }
        .accessibilityIdentifier("plan.day.unscheduled.handle")
    }

    private func settle(travel: CGFloat) {
        let next = PlanDrawerGeometry.isExpanded(afterTravel: travel, wasExpanded: isExpanded)
        withAnimation(InteractionMotion.dragRelease(reduceMotion: reduceMotion)) {
            pull = 0
            isExpanded = next
        }
        Haptic.pick.play()
    }
}

enum PlanDrawerGeometry {
    static func summary(anytimeCount: Int, unscheduledCount: Int) -> String {
        var parts: [String] = []
        if unscheduledCount > 0 { parts.append("\(unscheduledCount) unscheduled") }
        if anytimeCount > 0 { parts.append("\(anytimeCount) anytime today") }
        return parts.joined(separator: " · ")
    }

    /// The same 56 pt travel threshold the Weekly shelf uses.
    static func isExpanded(afterTravel travel: CGFloat, wasExpanded: Bool) -> Bool {
        if travel > 56 { return true }
        if travel < -56 { return false }
        return wasExpanded
    }

    static let lipHeight: CGFloat = 52

    static func isVisible(anytimeCount: Int, unscheduledCount: Int) -> Bool {
        anytimeCount + unscheduledCount > 0
    }

    /// As tall as its rows need, never more than 40% of the screen, so a
    /// single task does not open a mostly empty panel over the day.
    static func expandedHeight(itemCount: Int, screenHeight: CGFloat) -> CGFloat {
        let rows = CGFloat(itemCount) * 76 + 32
        return min(rows, (screenHeight * 0.4).rounded())
    }
}


/// Which tasks the Anytime row holds; `PlanAnytimeChips` draws it.
enum PlanAnytimeRow {
    /// Planned for this day with no time on it. A start time left over from
    /// another day (work kept from Overdue Rescue) does not place a task on
    /// today's timeline, so it belongs here too — otherwise it is planned for
    /// today yet drawn nowhere.
    static func tasks(from snapshot: PlanDaySnapshot, calendar: Calendar = .current) -> [PlanningTaskSummary] {
        let dayStart = snapshot.day.startDate(calendar: calendar)
        // A manual block may own a task without writing a second time on it.
        var placed = Set(snapshot.blocks.compactMap(\.taskID))
        return snapshot.plannedTasks.filter { task in
            guard placed.insert(task.id).inserted else { return false }
            guard let start = task.scheduledStartAt, let dayStart else { return true }
            return calendar.isDate(start, inSameDayAs: dayStart) == false
        }
    }
}


/// Open work from earlier days — what Rescue decides, counted as Home counts it.
enum PlanRescuePool {
    static func count(_ tasks: [PlanningTaskSummary], now: Date = Date(), calendar: Calendar = .current) -> Int {
        FromEarlier.count(tasks, now: now, calendar: calendar)
    }
}

/// A lens's receipt, with Undo for the change it names.
struct PlanReceiptRow: View {
    let store: PlanStore
    let identifier: String

    var body: some View {
        if let receipt = store.receipt {
            ReceiptBar(
                ActionReceiptPresentation(id: receipt.id, message: receipt.message, detail: receipt.detail),
                performUndo: { await store.undo(receipt) },
                destination: nil,
                onDismiss: { store.clearReceipt() }
            )
            .id(receipt.id)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityIdentifier(identifier)
        }
    }
}
