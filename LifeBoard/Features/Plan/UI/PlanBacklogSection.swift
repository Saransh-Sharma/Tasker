import SwiftUI
import UIKit

/// The `backlog` lens of `PlanRootView`, lifted out of the root as a
/// `struct: View` so it gets its own `body` call — see the `-Onone` stack note
/// at the foot of `PlanRootView.swift`.
///
/// Every piece of filter state stays owned by the root and arrives here as a
/// `@Binding`. Moving the `@State` down would look tidier and would silently
/// change behaviour: the section is torn down when the lens switches away, so
/// locally-owned filters would reset on every visit.
struct PlanBacklogSection: View {
    let store: PlanStore
    let lens: PlanLens
    @Binding var showsTaskLibrary: Bool
    @Binding var backlogSearch: String
    @Binding var backlogContextFilter: BacklogContextFilter
    @Binding var backlogReadinessFilter: BacklogReadinessFilter
    @Binding var backlogEnergyFilter: BacklogEnergyFilter
    @Binding var backlogDurationFilter: BacklogDurationFilter
    @Binding var backlogProjectFilter: BacklogProjectFilter
    @Binding var selectedTaskIDs: Set<UUID>
    @Binding var pendingBacklogDeletionTaskIDs: Set<UUID>
    @Binding var showsBacklogDeletionConfirmation: Bool
    @Binding var pendingFocusSetup: FocusSetupContext?
    let onOpenTask: (UUID) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // `LazyVStack`, not `VStack`: these rows were direct children of the
        // root's own `LazyVStack` and a backlog is unbounded, so eager layout
        // here would be a behaviour change, not just a restyle. The spacing is
        // restated because the parent's no longer reaches these children.
        LazyVStack(spacing: 16) {
            if let snapshot = store.backlogSnapshot {
                backlogControls
                if let undoState = store.backlogDeletionUndoState {
                    deletionUndoBanner(undoState)
                } else if let receipt = store.receipt {
                    // What the last change here did, with Undo. Bulk moves used
                    // to land in silence, and Archive had no way back.
                    changeReceiptBar(receipt)
                }
                if !selectedTaskIDs.isEmpty { bulkActionBar }
                let filtered = snapshot.groups.mapValues { filteredBacklogTasks($0) }
                ForEach(BacklogGroup.allCases, id: \.self) { group in
                    let values = filtered[group] ?? []
                    if !values.isEmpty {
                        LazyVStack(spacing: 0) {
                            PlanSectionHeader(title(group), systemImage: symbol(group))
                            ForEach(values) { task in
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
                                .lifeBoardScrollEntrance()
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 12)
                        .background(Color(SemanticColorTokens.foundationSurfaceRecessed),
                                    in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                    }
                }
                if snapshot.groups.values.allSatisfy(\.isEmpty) {
                    PlanEmptyCard(
                        title: String(localized: "Backlog clear"),
                        detail: nil,
                        symbol: "checkmark.seal"
                    )
                } else if filtered.values.allSatisfy(\.isEmpty) {
                    StatusSurface(state: .empty, title: String(localized: "No matching tasks"), message: "",
                                  actionTitle: String(localized: "Clear filters"), action: clearFilters)
                }
            } else {
                // Loading and empty are different states, and this branch is the
                // difference between "still reading" and "nothing here".
                PlanBacklogSkeleton()
            }
        }
        .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: store.receipt)
    }

    private func clearFilters() {
        backlogSearch = ""
        backlogContextFilter = .all
        backlogReadinessFilter = .all
        backlogEnergyFilter = .all
        backlogDurationFilter = .all
        backlogProjectFilter = .all
    }

    /// Search, then one wrapping line of controls: the filter menu, the filters
    /// in force, and the way into every task list. Five menus that each said
    /// "All …" pushed the first task below the middle of the screen.
    private var backlogControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search backlog", text: $backlogSearch, prompt: Text("Search backlog").foregroundColor(Color(SemanticColorTokens.inkSecondary)))
                .textFieldStyle(.plain)
                // Clay well, not the system rounded border: that drew a pure white
                // box on warm paper and a pure black one in dark appearance.
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .lifeBoardClaySurface(.well, cornerRadius: Radius.field)
                .accessibilityIdentifier("plan.backlog.search")
            OptionFlow(spacing: 8) {
                filterMenu
                ForEach(activeFilters) { filter in
                    Button {
                        Haptic.pick.play()
                        remove(filter.kind)
                    } label: {
                        HStack(spacing: 8) {
                            Text(filter.title)
                            Image(systemName: "xmark").imageScale(.small).accessibilityHidden(true)
                        }
                    }
                    .accessibilityLabel("Remove filter \(filter.title)")
                    .accessibilityIdentifier("plan.backlog.filter.remove.\(filter.kind.rawValue)")
                }
                Button("Task lists", systemImage: "checklist") { showsTaskLibrary = true }
                    .accessibilityHint("Opens all task lists")
                    .accessibilityIdentifier("plan.taskLibrary.open")
            }
            .buttonStyle(.lifeBoardChip)
            .lifeBoardMotion(.localState, value: activeFilters)
        }
        .padding(12)
        .background(Color(SemanticColorTokens.foundationSurfaceRecessed), in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }

    private var filterMenu: some View {
        Menu("Filter", systemImage: "line.3.horizontal.decrease") {
            Group {
                Picker("Context", selection: $backlogContextFilter) {
                    ForEach(BacklogContextFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Readiness", selection: $backlogReadinessFilter) {
                    ForEach(BacklogReadinessFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Energy", selection: $backlogEnergyFilter) {
                    ForEach(BacklogEnergyFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Duration", selection: $backlogDurationFilter) {
                    ForEach(BacklogDurationFilter.allCases) { Text($0.title).tag($0) }
                }
                Picker("Project", selection: $backlogProjectFilter) {
                    ForEach(BacklogProjectFilter.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            // Each shows as one row with its current choice.
            .pickerStyle(.menu)
        }
        .accessibilityIdentifier("plan.backlog.filter")
    }

    private var activeFilters: [BacklogActiveFilter] {
        BacklogActiveFilter.active(
            context: backlogContextFilter,
            readiness: backlogReadinessFilter,
            energy: backlogEnergyFilter,
            duration: backlogDurationFilter,
            project: backlogProjectFilter
        )
    }

    private func remove(_ kind: BacklogActiveFilter.Kind) {
        switch kind {
        case .context: backlogContextFilter = .all
        case .readiness: backlogReadinessFilter = .all
        case .energy: backlogEnergyFilter = .all
        case .duration: backlogDurationFilter = .all
        case .project: backlogProjectFilter = .all
        }
    }

    private var bulkActionBar: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("\(selectedTaskIDs.count) selected").font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Button("Clear") { selectedTaskIDs.removeAll() }
                    .buttonStyle(.plain)
                    .lifeboardFont(.buttonSmall)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            ScrollView(.horizontal) {
                HStack {
                    PlanMoveButton(taskIDs: Array(selectedTaskIDs)) { selectedTaskIDs.removeAll() }
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        pendingBacklogDeletionTaskIDs = selectedTaskIDs
                        showsBacklogDeletionConfirmation = true
                    }
                    Menu("Context", systemImage: "person.2") {
                        ForEach(PlanningContext.allCases, id: \.self) { context in
                            Button(context.displayName) {
                                runBulk { await store.bulkUpdate($0, context: context) }
                            }
                        }
                    }
                }
                .buttonStyle(.lifeBoardChip)
            }
            .scrollIndicators(.hidden)
        }
        .padding(12)
        .background(Color(SemanticColorTokens.foundationSurfaceSelected), in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
        .accessibilityIdentifier("plan.backlog.bulkActions")
    }

    private func deletionUndoBanner(_ state: BacklogDeletionUndoState) -> some View {
        ReceiptBar(
            ActionReceiptPresentation(
                id: state.receiptID,
                message: PlanReceipt.Copy.tasksDeleted(state.deletedCount).message
            ),
            undo: {
                Task {
                    if await store.undo(receiptID: state.receiptID) == false { Haptic.fail.play() }
                }
            },
            onDismiss: {
                withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)) {
                    store.dismissBacklogDeletionReceipt()
                }
            }
        )
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityIdentifier("plan.backlog.deletionUndo")
    }

    private func changeReceiptBar(_ receipt: PlanReceipt) -> some View {
        ReceiptBar(
            ActionReceiptPresentation(id: receipt.id, message: receipt.message, detail: receipt.detail),
            undo: {
                Task {
                    if await store.undo(receipt) == false { Haptic.fail.play() }
                }
            },
            onDismiss: {
                withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)) {
                    store.clearReceipt()
                }
            }
        )
        .id(receipt.id)
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityIdentifier("plan.backlog.bulkReceipt")
    }

    /// Commits a bulk change; the store names it. A failed write already raises
    /// Plan's error alert, so here it only plays the haptic.
    private func runBulk(_ apply: @escaping (Set<UUID>) async -> Void) {
        let ids = selectedTaskIDs
        let before = store.lastMutationReceiptID
        selectedTaskIDs.removeAll()
        Task {
            await apply(ids)
            let didCommit = store.lastMutationReceiptID != nil && store.lastMutationReceiptID != before
            (didCommit ? Haptic.commit : Haptic.fail).play()
        }
    }

    private func title(_ group: BacklogGroup) -> String {
        switch group {
        case .inbox: "Inbox"
        case .thisWeek: "This week"
        case .nextWeek: "Next week"
        case .later: "Later"
        case .someday: DecisionDestination.someday.title
        case .reference: "Reference"
        case .waiting: "Waiting"
        case .paused: "Paused"
        case .archived: "Archived"
        }
    }

    private func symbol(_ group: BacklogGroup) -> String {
        switch group {
        case .inbox: "tray"; case .thisWeek: "calendar"; case .nextWeek: "calendar.badge.plus"
        case .later: "clock"; case .someday: "sparkles"; case .reference: "books.vertical"
        case .waiting: "hourglass"; case .paused: "pause.circle"; case .archived: "archivebox"
        }
    }

    private func filteredBacklogTasks(_ values: [PlanningTaskSummary]) -> [PlanningTaskSummary] {
        let query = backlogSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return values.filter { task in
            let matchesSearch = query.isEmpty || task.title.localizedCaseInsensitiveContains(query)
            let matchesContext: Bool
            switch backlogContextFilter {
            case .all: matchesContext = true
            case .work: matchesContext = task.metadata.planningContext == .work
            case .personal: matchesContext = task.metadata.planningContext == .personal
            case .neutral: matchesContext = task.metadata.planningContext == .neutral
            }
            let matchesReadiness: Bool
            switch backlogReadinessFilter {
            case .all: matchesReadiness = true
            case .ready: matchesReadiness = task.dependenciesReady
            case .blocked: matchesReadiness = !task.dependenciesReady
            case .estimateMissing: matchesReadiness = task.estimatedDuration == nil
            case .hasDeadline: matchesReadiness = task.dueDate != nil
            }
            let matchesEnergy: Bool
            switch backlogEnergyFilter {
            case .all: matchesEnergy = true
            case .low: matchesEnergy = task.requiredEnergy.map { $0 <= 2 } ?? false
            case .medium: matchesEnergy = task.requiredEnergy == 3
            case .high: matchesEnergy = task.requiredEnergy.map { $0 >= 4 } ?? false
            case .missing: matchesEnergy = task.requiredEnergy == nil
            }
            let matchesDuration: Bool
            switch backlogDurationFilter {
            case .all: matchesDuration = true
            case .quick: matchesDuration = task.estimatedDuration.map { $0 <= 15 * 60 } ?? false
            case .short: matchesDuration = task.estimatedDuration.map { $0 <= 30 * 60 } ?? false
            case .hour: matchesDuration = task.estimatedDuration.map { $0 <= 60 * 60 } ?? false
            case .long: matchesDuration = task.estimatedDuration.map { $0 > 60 * 60 } ?? false
            case .missing: matchesDuration = task.estimatedDuration == nil
            }
            let matchesProject: Bool
            switch backlogProjectFilter {
            case .all: matchesProject = true
            case .assigned: matchesProject = task.projectID != nil
            case .unassigned: matchesProject = task.projectID == nil
            }
            return matchesSearch && matchesContext && matchesReadiness && matchesEnergy && matchesDuration && matchesProject
        }
    }
}
