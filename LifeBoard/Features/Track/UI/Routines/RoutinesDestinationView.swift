import SwiftUI

enum RoutineDestinationFocus: Hashable {
    case collection(RoutineCollectionFocus)
    case routine(UUID)
}

struct RoutinesDestinationView: View {
    @State private var store: TrackFoundationStore
    private let focus: RoutineDestinationFocus
    private let sourcePickerRepository: any TypedSourcePickerRepository
    private let router: AppRouter
    @State private var showsComposer = false
    @State private var editingRoutine: RoutineDefinition?
    @State private var pendingDeletion: RoutineDefinition?
    @State private var runner = RoutineRunnerPresentation()
    @State private var showsArchived = false
    /// Keeps the page drawn while it closes over the routine it just lost.
    @State private var leaving: RoutineDefinition?

    init(
        repository: CoreDataTrackFoundationRepository,
        phaseIIRepository: any PhaseIIRepository,
        linkedMutationApplier: (any RoutineLinkedMutationApplying)?,
        sourcePickerRepository: any TypedSourcePickerRepository,
        router: AppRouter,
        focus: RoutineDestinationFocus
    ) {
        _store = State(initialValue: TrackFoundationStore(
            repository: repository,
            phaseIIRepository: phaseIIRepository,
            linkedMutationApplier: linkedMutationApplier
        ))
        self.sourcePickerRepository = sourcePickerRepository
        self.router = router
        self.focus = focus
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if store.isLoading, store.routines.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else if let error = store.errorMessage, store.routines.isEmpty {
                    StatusSurface(
                        state: .recoverableError,
                        title: String(localized: "Couldn’t load routines"),
                        message: error
                    )
                    Button("Try again") { Task { await store.load() } }
                        .buttonStyle(.lifeBoardPrimaryCompact)
                        .frame(maxWidth: .infinity, minHeight: 44)
                } else {
                    RoutineFinishReceiptBar(store: store)
                    destinationContent
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
        .background { FeatureScenicCanvas(.routines) }
        .titleShownInContent(navigationTitle)
        .accessibilityIdentifier("track.routines.destination")
        .task { await store.load() }
        .sheet(isPresented: $showsComposer, onDismiss: { editingRoutine = nil }) {
            RoutineComposerSheet(store: store, routine: editingRoutine, sourcePickerRepository: sourcePickerRepository)
        }
        .modifier(RoutineStartChoice(store: store) { runner.open() })
        .modifier(RoutineLibraryRunnerCover(store: store, presentation: $runner))
        .sheet(isPresented: $showsArchived, onDismiss: { store.errorMessage = nil }) {
            ArchivedRoutinesSheet(store: store)
        }
        .confirmationDialog(
            "Delete routine?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete routine", role: .destructive) {
                guard let routine = pendingDeletion else { return }
                pendingDeletion = nil
                Task {
                    leaving = routine
                    await store.deleteRoutine(routine)
                    if store.errorMessage == nil { router.leaveRoutine(routine.id) } else { leaving = nil }
                }
            }
            Button("Cancel", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("Past runs stay in history.")
        }
        .alert("Couldn’t save changes", isPresented: Binding(
            get: { store.errorMessage != nil && store.routines.isEmpty == false && showsArchived == false },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var destinationContent: some View {
        switch focus {
        case .collection:
            collectionContent
        case .routine(let id):
            if let routine = store.routines.first(where: { $0.id == id }) ?? leaving {
                routineDetail(routine)
            } else {
                StatusSurface(
                    state: .unavailable,
                    title: String(localized: "Routine not found"),
                    message: String(localized: "It may be archived or deleted.")
                )
                Button("View all routines") {
                    router.openLeaf(.routines(.library), in: .track)
                }
                .buttonStyle(.lifeBoardPrimaryCompact)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    private var collectionContent: some View {
        Group {
            RoutineArchiveReceiptBar(store: store)
            HStack(alignment: .top, spacing: 12) {
                SceneryTitle(collectionHeading)
                Spacer(minLength: 8)
                Button("Add routine", systemImage: "plus") {
                    editingRoutine = nil
                    showsComposer = true
                }
                .buttonStyle(.lifeBoardPrimaryCompact)
                // One line: the label wrapped to "Add / routine" in a pill.
                .fixedSize()
                .frame(minHeight: 44)
            }

            if let run = store.activeRoutineRun {
                Button {
                    store.reopenRoutine()
                    runner.open()
                } label: {
                    Label("Continue \(run.versionSnapshot.title)", systemImage: "play.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.lifeBoardPrimaryCompact)
                .accessibilityIdentifier("routines.continueActive")
            }

            if displayedRoutines.isEmpty {
                StatusSurface(
                    state: .empty,
                    title: String(localized: "No routines here"),
                    // "" drops the body line: the Add routine button is right above.
                    message: isDaypartFocus
                        ? String(localized: "None scheduled for this time of day.")
                        : ""
                )
                if case .collection(.daypart) = focus {
                    Button("View all routines") { router.openLeaf(.routines(.library), in: .track) }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            } else if isDaypartFocus {
                rows(displayedRoutines)
            } else {
                ForEach(RoutineLibraryGroup.groups(
                    displayedRoutines,
                    dueNow: store.snapshot.dueRoutines,
                    schedules: store.routineSchedules
                )) { group in
                    Text(group.kind.title)
                        .font(Typography.sectionTitle())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("routines.group.\(group.kind)")
                    rows(group.routines)
                }
            }
            ArchivedCountRow(count: isDaypartFocus ? 0 : store.archivedRoutines.count, identifier: "routines.archived.open") {
                showsArchived = true
            }
        }
    }

    private func rows(_ routines: [RoutineDefinition]) -> some View {
        ForEach(routines) { routine in
            RoutineRow(store: store, routine: routine) {
                router.push(.routine(routine.id), in: .track)
            } didStart: {
                runner.open()
            }
        }
    }

    private func routineDetail(_ routine: RoutineDefinition) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SceneryTitle(routine.title)
            routineSummaryCard(routine)

            Text("Steps").font(Typography.sectionTitle())
            VStack(alignment: .leading, spacing: 8) {
                ForEach(routine.steps.sorted(by: { $0.ordinal < $1.ordinal })) { step in
                    RoutineStepSummaryRow(step: step)
                }
            }
            .trackClayCard()

            Text("History").font(Typography.sectionTitle())
            routineHistory(routine)
        }
    }

    /// The facts and the actions, on clay: the sky behind them is dark at
    /// night and pale by day.
    private func routineSummaryCard(_ routine: RoutineDefinition) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(routine.factLine)
                if let schedule = store.routineSchedules.first(where: { $0.routineID == routine.id }) {
                    Text(scheduleDescription(schedule))
                }
            }
            .font(.lifeboard(.support))
            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))

            Button {
                primaryRoutineAction(routine)
            } label: {
                Label(primaryRoutineActionTitle(routine), systemImage: "play.fill")
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.lifeBoardPrimaryCompact)
            .accessibilityIdentifier("routine.primaryAction")

            HStack(spacing: 12) {
                Button("Edit routine", systemImage: "pencil") {
                    editingRoutine = routine
                    showsComposer = true
                }
                .buttonStyle(.lifeBoardChip)
                .frame(maxWidth: .infinity, minHeight: 44)
                Menu {
                    Button("Archive routine", systemImage: "archivebox") {
                        Task {
                            leaving = routine
                            if await store.archiveRoutine(routine) { router.leaveRoutine(routine.id) } else { leaving = nil }
                        }
                    }
                    Button("Delete routine", systemImage: "trash", role: .destructive) {
                        pendingDeletion = routine
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle").frame(minHeight: 44)
                }
            }
        }
        .trackClayCard()
    }

    private func routineHistory(_ routine: RoutineDefinition) -> some View {
        let history = store.routineRuns
            .filter { $0.routineID == routine.id }
            .sorted { $0.startedAt > $1.startedAt }
        return VStack(alignment: .leading, spacing: 8) {
            if history.isEmpty {
                Text("No runs yet")
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            } else {
                ForEach(history.prefix(30)) { run in
                    RoutineRunHistoryRow(run: run)
                }
            }
        }
        .trackClayCard()
    }

    private var isDaypartFocus: Bool {
        if case .collection(.daypart) = focus { return true }
        return false
    }

    private var displayedRoutines: [RoutineDefinition] {
        let active = store.routines.filter { $0.isArchived == false }
        guard case .collection(.daypart(let daypart)) = focus else {
            return active.sorted { $0.updatedAt > $1.updatedAt }
        }
        let matchingIDs = Set(store.routineSchedules.filter {
            $0.isEnabled && ($0.daypart == nil || $0.daypart == daypart)
        }.map(\.routineID))
        return active.filter { matchingIDs.contains($0.id) }.sorted { $0.updatedAt > $1.updatedAt }
    }

    private var collectionHeading: String {
        guard case .collection(.daypart(let daypart)) = focus else { return String(localized: "Routines") }
        let name = daypart.trackDisplayName
        return String(localized: "\(name) routines")
    }

    private var navigationTitle: String {
        if case .routine = focus { return String(localized: "Routine") }
        return String(localized: "Routines")
    }

    private func primaryRoutineActionTitle(_ routine: RoutineDefinition) -> String {
        guard let active = store.activeRoutineRun else { return String(localized: "Start routine") }
        let activeTitle = active.versionSnapshot.title
        return active.routineID == routine.id
            ? String(localized: "Continue routine")
            : String(localized: "Continue \(activeTitle)")
    }

    private func primaryRoutineAction(_ routine: RoutineDefinition) {
        if store.activeRoutineRun != nil {
            store.reopenRoutine()
            runner.open()
        } else {
            Task {
                await store.chooseRoutineStart(routine)
                if store.presentedRoutineRun != nil { runner.open() }
            }
        }
    }

    private func scheduleDescription(_ schedule: RoutineSchedule) -> String {
        let reminder = schedule.daypart == nil ? nil : schedule.reminderTimeMinutes
        let time = reminder.map { RoutineReminderTime.date(minutes: $0).formatted(date: .omitted, time: .shortened) }
            ?? schedule.daypart?.trackDisplayName ?? String(localized: "Any time")
        let days = schedule.weekdays.count
        let cadence = switch days {
        case 7: String(localized: "Every day")
        case 1: String(localized: "1 day a week")
        default: String(localized: "\(days) days a week")
        }
        return "\(time) · \(cadence)"
    }
}

/// A step on the routine's page: its name, its time, and "In short" when kept.
private struct RoutineStepSummaryRow: View {
    let step: RoutineStep

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "circle")
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(step.title).font(.lifeboard(.body))
                if facts.isEmpty == false {
                    Text(facts.joined(separator: " · "))
                        .font(.lifeboard(.caption1))
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private var facts: [String] {
        var facts: [String] = []
        if step.plannedDuration > 0 {
            facts.append(LifeBoardDuration.text(minutes: max(1, Int((step.plannedDuration / 60).rounded()))))
        }
        if step.isKeptInShort { facts.append(String(localized: "In short")) }
        return facts
    }
}
