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
                let filtered = snapshot.groups.mapValues { filteredBacklogTasks($0) }
                backlogControls
                if !filters.active.isEmpty || !backlogSearch.isEmpty {
                    let count = Set(filtered.values.flatMap { $0.map(\.id) }).count
                    if count > 0 {
                        HStack {
                            Text(count == 1 ? String(localized: "1 match") : String(localized: "\(count) matches"))
                                .monospacedDigit()
                            Spacer()
                            Button(filters.active.isEmpty ? "Clear search" : "Clear filters", action: clearFilters)
                                .frame(minHeight: 44)
                        }
                        .lifeboardFont(.support)
                    }
                }
                if let undoState = store.backlogDeletionUndoState {
                    deletionUndoBanner(undoState)
                } else if let receipt = store.receipt {
                    // What the last change here did, with Undo. Bulk moves used
                    // to land in silence, and Archive had no way back.
                    changeReceiptBar(receipt)
                }
                if !selectedTaskIDs.isEmpty { bulkActionBar }
                ForEach(PlanBacklogGrouping.sections(filtered)) { entry in
                    let values = entry.tasks
                    if !values.isEmpty {
                        LazyVStack(spacing: 0) {
                            PlanSectionHeader(title(entry.id), systemImage: symbol(entry.id))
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
                                  actionTitle: filters.active.isEmpty ? String(localized: "Clear search") : String(localized: "Clear filters"),
                                  action: clearFilters)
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
        if filters.active.isEmpty {
            backlogSearch = ""
        } else {
            apply(BacklogFilters())
        }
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
                ForEach(filters.active) { filter in
                    Button {
                        Haptic.pick.play()
                        var next = filters
                        next.clear(filter.kind)
                        apply(next)
                    } label: {
                        HStack(spacing: 8) {
                            Text(filter.title)
                            Image(systemName: "xmark").imageScale(.small).accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.lifeBoardChip)
                    .accessibilityLabel("Remove filter \(filter.title)")
                    .accessibilityIdentifier("plan.backlog.filter.remove.\(filter.kind.rawValue)")
                }
                Button("Task lists", systemImage: "checklist") { showsTaskLibrary = true }
                    .buttonStyle(.lifeBoardChip)
                    .accessibilityHint("Opens all task lists")
                    .accessibilityIdentifier("plan.taskLibrary.open")
            }
            .lifeBoardMotion(.localState, value: filters)
        }
        .padding(12)
        .background(Color(SemanticColorTokens.foundationSurfaceRecessed), in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }

    /// Buttons, not `Picker`s, and outside the chips' button style. That style
    /// reached the menu's own rows and drew each option as several dead ones,
    /// so the menu wears the chip's look on its label instead.
    private var filterMenu: some View {
        Menu {
            ForEach(BacklogActiveFilter.Kind.allCases) { kind in
                Menu(kind.title) {
                    ForEach(BacklogFilters.choices(for: kind)) { choice in
                        Button {
                            Haptic.pick.play()
                            var next = filters
                            next.select(choice)
                            apply(next)
                        } label: {
                            if filters.isSelected(choice) {
                                Label(choice.title, systemImage: "checkmark")
                            } else {
                                Text(choice.title)
                            }
                        }
                    }
                }
            }
        } label: {
            chipLabel("Filter", systemImage: "line.3.horizontal.decrease")
        }
        .accessibilityIdentifier("plan.backlog.filter")
    }

    private func chipLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .lifeboardFont(.buttonSmall)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .lifeBoardClaySurface(.resting, cornerRadius: Radius.pill)
            .contentShape(Capsule())
    }

    private var filters: BacklogFilters {
        BacklogFilters(
            context: backlogContextFilter,
            readiness: backlogReadinessFilter,
            energy: backlogEnergyFilter,
            duration: backlogDurationFilter,
            project: backlogProjectFilter
        )
    }

    private func apply(_ filters: BacklogFilters) {
        backlogContextFilter = filters.context
        backlogReadinessFilter = filters.readiness
        backlogEnergyFilter = filters.energy
        backlogDurationFilter = filters.duration
        backlogProjectFilter = filters.project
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
                        .buttonStyle(.lifeBoardChip)
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        pendingBacklogDeletionTaskIDs = selectedTaskIDs
                        showsBacklogDeletionConfirmation = true
                    }
                    .buttonStyle(.lifeBoardChip)
                    Menu {
                        ForEach(PlanningContext.allCases, id: \.self) { context in
                            Button(context.displayName) {
                                runBulk { await store.bulkUpdate($0, context: context) }
                            }
                        }
                    } label: {
                        chipLabel("Context", systemImage: "person.2")
                    }
                }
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
            performUndo: { await store.undo(receiptID: state.receiptID) },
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
            performUndo: { await store.undo(receipt) },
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

    private func title(_ section: PlanBacklogGrouping.Section) -> String {
        switch section {
        case .earlier: String(localized: "From earlier")
        case .group(let group): title(group)
        }
    }

    private func symbol(_ section: PlanBacklogGrouping.Section) -> String {
        switch section {
        case .earlier: "arrow.uturn.forward.circle"
        case .group(let group): symbol(group)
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
        filters.results(in: values, search: backlogSearch)
    }
}
