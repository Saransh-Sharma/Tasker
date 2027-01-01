import SwiftUI
import LifeBoardDomain

/// The task card's "other days" control: the day it lists, opening a calendar.
///
/// Not a compact `DatePicker`, whose label always spells out the year.
struct HomeTaskAgendaDatePicker: View {
    @Bindable var store: HomeLifeOSProjectionStore
    @State private var showsCalendar = false

    var body: some View {
        Button {
            Haptic.pick.play()
            showsCalendar = true
        } label: {
            Text(Self.title(for: store.taskAgenda.selectedDate, now: store.presentationDate))
                .lifeboardFont(.support)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Color(SemanticColorTokens.inkPrimary).opacity(0.08), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Task date")
        .accessibilityValue(store.taskAgenda.selectedDate.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
        .accessibilityIdentifier("home.tasks.datePicker")
        .popover(isPresented: $showsCalendar) { calendar }
        .onChange(of: store.taskAgendaDate) { _, _ in showsCalendar = false }
    }

    private var calendar: some View {
        DatePicker("Task date", selection: $store.taskAgendaDate, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .frame(minWidth: 320)
            .padding(12)
            .presentationCompactAdaptation(.popover)
    }

    /// "Dec 29"; the year only when it is not this one.
    nonisolated static func title(for date: Date, now: Date, calendar: Calendar = .current) -> String {
        let style = Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ).month(.abbreviated).day()
        return date.formatted(calendar.isDate(date, equalTo: now, toGranularity: .year) ? style : style.year())
    }
}

/// Starts a Focus session on a task without leaving Home's intent behind: the
/// session begins, then its surface opens. Absent where Plan's focus commands
/// are not wired, in which case "Start" opens Plan as it always did.
struct HomeStartFocusAction {
    /// What Home already knows about the task's slot, so starting does not
    /// have to reload the whole day first. `nil` when Home has no plan loaded.
    struct Hint {
        let timeBlockID: UUID?
        let duration: TimeInterval
    }

    /// Returns whether a session is running afterwards.
    let start: @MainActor (_ taskID: UUID, _ hint: Hint?) async -> Bool
}

/// Opens the Overdue Rescue deck — the same one Plan's Rescue card presents —
/// from Home's "From earlier" row. Absent where the shell has no rescue host, in
/// which case the row falls back to the week's overdue workspace.
struct HomeOpenOverdueRescueAction {
    let open: @MainActor () -> Void
}

extension EnvironmentValues {
    @Entry var homeStartFocus: HomeStartFocusAction? = nil
    @Entry var homeOpenOverdueRescue: HomeOpenOverdueRescueAction? = nil
}

struct HomeFocusNowWidget: View {
    @Environment(\.homeStartFocus) private var startFocus
    @State private var isStarting = false
    @State private var startFailure: String?
    /// `nil` before today has been read.
    let now: HomeNow?
    let lifeOSStore: HomeLifeOSProjectionStore
    let router: AppRouter
    let captureRouter: CaptureRouter
    let palette: DaypartPalette
    var onHideDose: (() -> Void)?
    var pager: HomeStackPager?
    var stacks: HomeCardStacks?
    var canAct: (HomeNowID) -> Bool = { _ in true }

    var body: some View {
        Group {
            switch lifeOSStore.heroLoadState(for: now) {
            case .loading: HomeHeroLoadingContent(palette: palette)
            case .failed: HomeLoadFailureNotice(lifeOSStore: lifeOSStore, density: .compact).padding(16)
            case .loaded:
                if let now {
                    // Once a minute: "in 12 min" and "12 min left" keep time.
                    ActiveVisibleTimeline(every: 60) { _ in
                        FolioDeck(now:now,pager:pager) {
                            card(now, at: lifeOSStore.presentationDate)
                        }
                            .lifeBoardMotion(.cardReflow, value: now.pageID)
                    }
                } else {
                    HomeHeroLoadingContent(palette: palette)
                }
            }
        }
        // The card outlives its hero now, so a failure must not follow the next one.
        .onChange(of: now?.hero.id) { _, _ in startFailure = nil }
    }

    private func card(_ now: HomeNow, at date: Date) -> some View {
        let task: PlanningTaskSummary? = if case .task(let item) = now.choice {
            lifeOSStore.planningTasks.first { $0.id == item.id }
        } else { nil }
        let isDose = if case .dose = now.choice { true } else { false }
        // The mode names itself on the ordinary card, never over a dose or an event.
        let showsLowEnergy = router.dashboardMode == .lowEnergy && (task != nil || now.isNextStep == false)
        return HomeNowCard(
            label: showsLowEnergy ? String(localized: "Low energy") : HomeSectionCopy.nowLabel(for: now, at: date),
            symbol: showsLowEnergy ? "leaf.fill" : HomeSectionCopy.heroSymbol(for: now.hero.priority),
            title: now.hero.title,
            fact: HomeNowFact.text(for: now, tasks: lifeOSStore.planningTasks, at: date),
            actionTitle: now.hero.primaryActionTitle,
            palette: palette,
            pageID: now.pageID,
            pager: pager,
            stacks: stacks,
            taskID: V2FeatureFlags.lifeBoardDailyLoopV1Enabled ? task?.id : nil,
            deadline: FolioUrgency.timedDeadline(task?.dueDate),
            onComplete: {
                guard let task, canAct(now.pageID) else { return false }
                return await lifeOSStore.setTaskCompletion(task, to: true)
            },
            onOpenTask: { if let task, canAct(now.pageID) { router.push(.taskDetail(task.id), in: .home) } },
            onHide: isDose ? onHideDose : nil,
            isBusy: isStarting,
            failureMessage: startFailure,
            onAction: { if canAct(now.pageID) { perform(now) } }
        )
    }

    /// The task's block today, or its estimate, from the plan Home already
    /// holds. Plan's default of 25 minutes when neither exists.
    private func focusHint(for taskID: UUID) -> HomeStartFocusAction.Hint? {
        guard let snapshot = lifeOSStore.planSnapshot else { return nil }
        if let block = snapshot.blocks.first(where: { $0.taskID == taskID }) {
            return .init(timeBlockID: block.id, duration: block.endAt.timeIntervalSince(block.startAt))
        }
        let task = lifeOSStore.planningTasks.first { $0.id == taskID }
        return .init(timeBlockID: nil, duration: task?.estimatedDuration ?? 25 * 60)
    }

    /// The task may have been completed or blocked on another device
    /// between the last refresh and the press.
    private func canStart(_ id: UUID) async -> Bool {
        guard let repository = lifeOSStore.planningRepository else { return false }
        guard let tasks = try? await repository.fetchOpenPlanningTasks() else { return false }
        let date = lifeOSStore.presentationDate
        if NowTaskPool.today(in: tasks, now: date).ready.contains(where: { $0.id == id }) { return true }
        let receipt = UserDefaults.standard.data(forKey: OnboardingFirstAction.key)
        return OnboardingFirstAction.read(receipt)?.startableTask(in: tasks, now: date)?.id == id
    }

    private func perform(_ now: HomeNow) {
        if case .nothingPlanned = now.choice {
            if lifeOSStore.isNothingPlannedToday(hasFinishedTasks: false) {
                lifeOSStore.taskReview = .anytime
            } else {
                router.openLeaf(.backlog, in: .plan)
            }
            Haptic.pick.play()
            return
        }
        switch HomeNowAction.resolve(now.hero) {
        case .pick:
            captureRouter.request(kind: .task, source: .shell)
            return
        case .startFocus(let taskID):
            // "Start" means start. It used to switch to the Plan tab and leave
            // the person to find the task and start it again from there.
            // The haptic follows the session actually starting; a start that
            // fails says so on the card instead of switching tabs silently.
            if let startFocus {
                guard isStarting == false else { return }
                isStarting = true
                stacks?.isStarting = true
                startFailure = nil
                stacks?.choseCard(at: lifeOSStore.presentationDate)
                Task { @MainActor in
                    defer {
                        isStarting = false
                        stacks?.isStarting = false
                    }
                    guard await canStart(taskID), canAct(now.pageID) else {
                        await lifeOSStore.retryTaskMutationRefresh()
                        if canAct(now.pageID) {
                            Haptic.fail.play()
                            startFailure = String(localized: "Couldn’t start focus. Try again.")
                        }
                        return
                    }
                    let started = await startFocus.start(taskID, focusHint(for: taskID))
                    if started {
                        Haptic.commit.play()
                    } else {
                        Haptic.fail.play()
                        startFailure = String(localized: "Couldn’t start focus. End any running session first.")
                    }
                }
                return
            }
            router.select(.plan)
        case .openFocus(let sessionID):
            router.navigate(.focusSession(sessionID), in: .plan)
        case .openRoutine(let routineID):
            router.openLeaf(.routine(routineID), in: .track)
        case .openTrack:
            // A dose is the one hero that lands here with somewhere to go.
            router.navigate(.careLibrary, in: .track)
        case .openPlan:
            router.navigate(.planDay, in: .plan)
        case .closeDay:
            router.push(.dayClose(lifeOSStore.presentationDate), in: .home)
        }
        Haptic.pick.play()
    }
}

struct HomeLifeSnapshotWidget: View {
    let lifeOSStore: HomeLifeOSProjectionStore
    let router: AppRouter
    let captureRouter: CaptureRouter
    let palette: DaypartPalette
    let selectedMood: JournalMood
    let moodEnergy: Int?
    @Binding var showsMoodDial: Bool

    var body: some View {
        HomeLifeSnapshotCardContent(
            mood: selectedMood == .none ? String(localized: "Check in") : selectedMood.title,
            moodLabel: moodEnergy.map { energy in String(localized: "Mood · energy \(energy)") } ?? String(localized: "Mood"),
            hydration: HomeSectionCopy.hydrationLabel(lifeOSStore), lowEnergy: router.dashboardMode == .lowEnergy,
            palette: palette, onMood: { showsMoodDial = true },
            onHydration: { captureRouter.request(kind: .hydration, source: .shell) },
            onTrack: { router.select(.track) }
        )
    }
}

struct HomeCareWidget: View {
    let preset: WidgetSizePreset
    let lifeOSStore: HomeLifeOSProjectionStore
    let router: AppRouter
    let daypart: ResolvedDaypart
    let palette: DaypartPalette

    var body: some View {
        let events = lifeOSStore.trackSnapshot?.unresolvedMedicationEvents ?? []
        HomeActionQueueCardContent(
            title: String(localized: "\(HomeSectionCopy.daypartName(daypart)) care"), symbol: "cross.case.fill",
            rows: events.map { event in
                let row = HomeSectionCopy.medicationRow(
                    name: lifeOSStore.medicationNames[event.medicationID],
                    scheduledAt: event.scheduledAt,
                    isPastDue: event.status == .unresolved || event.scheduledAt < Date()
                )
                return .init(id: event.id, title: row.title, symbol: "pills", detail: row.detail)
            },
            limit: HomeCardPresentationStyle(kind: .care, preset: preset).rowLimit(lowEnergy: router.dashboardMode == .lowEnergy),
            statusMessage: events.isEmpty ? String(localized: "No doses to log") : nil,
            statusSymbol: "checkmark.circle", actionTitle: String(localized: "Open Care"), identifier: "care", palette: palette,
            onOpen: { router.navigate(.careLibrary, in: .track) },
            onOpenRow: { _ in router.navigate(.careLibrary, in: .track) }
        )
    }
}

struct HomeTasksWidget: View {
    @Environment(\.homeDayProjection) private var dayProjection
    let preset: WidgetSizePreset
    let placementID: UUID
    let lifeOSStore: HomeLifeOSProjectionStore
    let router: AppRouter
    let captureRouter: CaptureRouter
    let hasPlanningRepository: Bool
    let palette: DaypartPalette
    let motionAnimation: Animation?
    let reduceMotion: Bool
    /// What the Now card on the same screen already shows.
    var nowCard: HomeNowCardContext = .hidden
    @Binding var expandedTaskWidgetIDs: Set<UUID>

    var body: some View {
        let undoID = lifeOSStore.lastCompletionReceiptID
        HomeTasksCardContent(
            tasks: HomeTaskList.rows(
                in: lifeOSStore.taskAgenda, nowTaskID: nowCard.taskID, today: lifeOSStore.presentationDate
            ),
            title: HomeSectionCopy.taskWidgetTitle(lifeOSStore),
            emptyMessage: emptyMessage,
            isLoading: isLoading,
            hasPlanningRepository: hasPlanningRepository,
            collapsedLimit: HomeCardPresentationStyle(kind: .tasks, preset: preset).rowLimit(lowEnergy: router.dashboardMode == .lowEnergy),
            isExpanded: expandedTaskWidgetIDs.contains(placementID),
            allowsCompletion: V2FeatureFlags.lifeBoardDailyLoopV1Enabled,
            completedTask: lifeOSStore.lastCompletedTask,
            refreshFailure: refreshFailure,
            palette: palette,
            dateControls: HomeTaskAgendaDatePicker(store: lifeOSStore),
            taskWidgetAnimation: reduceMotion ? nil : motionAnimation,
            agendaDate: lifeOSStore.taskAgenda.selectedDate,
            mutationError: lifeOSStore.taskMutationError,
            onComplete: { task in await lifeOSStore.setTaskCompletion(task, to: true) },
            onOpen: { router.navigate(.taskDetail($0.id), in: .home) },
            onAdd: { captureRouter.request(kind: .task, source: .widget) },
            onUndo: {
                if let undoID { Task { await lifeOSStore.undoTaskCompletion(undoID) } }
            },
            onRetry: { Task { await lifeOSStore.retryTaskMutationRefresh() } },
            onToggleExpansion: {
                withAnimation(reduceMotion ? nil : motionAnimation) {
                    lifeOSStore.resetTaskAgendaDateToToday()
                    if expandedTaskWidgetIDs.contains(placementID) {
                        expandedTaskWidgetIDs.remove(placementID)
                    } else {
                        expandedTaskWidgetIDs.insert(placementID)
                    }
                }
            }
        )
    }

    private var isLoading: Bool {
        lifeOSStore.loadState == .loading
            || (lifeOSStore.isAwaitingFirstPlan && lifeOSStore.taskAgenda.dueTasks.isEmpty)
    }

    /// `nil` after a failed load: Home's notice says so once, and an empty
    /// line here would claim a day nobody has read.
    private var emptyMessage: String? {
        guard lifeOSStore.loadState != .failed else { return nil }
        let agenda = lifeOSStore.taskAgenda
        // The only task today is in the Now card.
        if agenda.dueTasks.isEmpty == false { return String(localized: "Nothing else today") }
        let showsToday = Calendar.current.isDate(agenda.selectedDate, inSameDayAs: lifeOSStore.presentationDate)
        let hasFinishedTasks = (dayProjection?.snapshot.completionRate ?? 0) > 0
        if showsToday, lifeOSStore.isNothingPlannedToday(hasFinishedTasks: hasFinishedTasks) {
            // Said once: the Now card says it when it is on screen.
            return nowCard.saysNothingPlanned ? nil : String(localized: "Nothing planned")
        }
        return HomeSectionCopy.taskWidgetEmptyMessage(lifeOSStore)
    }

    private var refreshFailure: String? {
        if case .failed(let message) = lifeOSStore.lastTaskMutationRefreshOutcome { return message }
        return nil
    }
}

struct HomeRoutinesWidget: View {
    let preset: WidgetSizePreset
    let lifeOSStore: HomeLifeOSProjectionStore
    let projectionAdapter: HomeProjectionCoordinator
    let router: AppRouter
    let hasTrackFoundationRepository: Bool
    let daypart: ResolvedDaypart
    let palette: DaypartPalette

    var body: some View {
        HomeActionQueueCardContent(
            title: String(localized: "\(HomeSectionCopy.daypartName(daypart)) routines"), symbol: "repeat", rows: rows,
            limit: HomeCardPresentationStyle(kind: .routines, preset: preset).rowLimit(lowEnergy: router.dashboardMode == .lowEnergy),
            statusMessage: statusMessage, statusSymbol: statusSymbol,
            actionTitle: String(localized: "View routines"), identifier: "routines", palette: palette,
            titleIsAction: true, onOpen: openDaypart,
            onOpenRow: { id in
                if lifeOSStore.trackSnapshot?.dueRoutines.isEmpty != false {
                    router.navigate(.habitBoard, in: .track)
                } else {
                    router.openLeaf(.routine(id), in: .track)
                }
            }
        )
    }

    private var rows: [HomeCardQueueRow] {
        let routines = lifeOSStore.trackSnapshot?.dueRoutines ?? []
        if !routines.isEmpty { return routines.map { .init(id: $0.id, title: $0.title, symbol: "figure.mind.and.body", accessibilityIdentifier: "home.routine.\($0.id.uuidString)") } }
        if let habit = (projectionAdapter.snapshot.recoveryHabits + projectionAdapter.snapshot.currentHabits).first {
            return [.init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, title: habit, symbol: "repeat", accessibilityIdentifier: "home.routines.openHabitBoard")]
        }
        return []
    }

    private var statusMessage: String? {
        if !hasTrackFoundationRepository { return String(localized: "Couldn’t load routines.") }
        if lifeOSStore.isLoading && lifeOSStore.trackSnapshot == nil { return String(localized: "Loading…") }
        return rows.isEmpty ? String(localized: "No routines due now") : nil
    }

    private var statusSymbol: String {
        if !hasTrackFoundationRepository { return "exclamationmark.triangle" }
        return lifeOSStore.isLoading && lifeOSStore.trackSnapshot == nil ? "hourglass" : "checkmark.circle"
    }

    private func openDaypart() {
        router.openLeaf(.routines(.daypart(daypart)), in: .track)
    }
}

struct HomeCapacityWidget: View {
    let lifeOSStore: HomeLifeOSProjectionStore
    let projectionAdapter: HomeProjectionCoordinator
    let router: AppRouter
    let palette: DaypartPalette

    var body: some View {
        HomeCapacityCardContent(
            title: router.dashboardMode == .lowEnergy ? String(localized: "Protected rest") : String(localized: "Capacity"),
            summary: summary,
            detail: detail,
            needsSetup: lifeOSStore.planSnapshot?.capacity == nil && projectionAdapter.snapshot.calendarNeedsSetup,
            palette: palette,
            onOpen: { router.navigate(.planDay, in: .plan) }
        )
    }

    private var summary: String {
        if let capacity = lifeOSStore.daySize {
            return capacity.overloadDuration > 0
                ? String(localized: "\(HomeSectionCopy.duration(capacity.overloadDuration)) over capacity")
                : String(localized: "\(HomeSectionCopy.duration(capacity.remainingKnownCapacity)) free")
        }
        if let freeUntil = projectionAdapter.snapshot.freeUntil {
            let time = freeUntil.formatted(date: .omitted, time: .shortened)
            return String(localized: "Free until \(time)")
        }
        return String(localized: "Free time unknown")
    }

    private var detail: String {
        if let capacity = lifeOSStore.daySize {
            return capacity.isEstimateIncomplete
                ? String(localized: "Some tasks have no estimate")
                : String(localized: "\(HomeSectionCopy.duration(capacity.usableDuration)) available today")
        }
        if projectionAdapter.snapshot.freeUntil != nil {
            return HomeSectionCopy.capacityDescription(router: router, projectionAdapter: projectionAdapter)
        }
        return String(localized: "Add estimates to see free time.")
    }
}
