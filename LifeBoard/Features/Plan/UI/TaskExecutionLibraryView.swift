import SwiftUI
import UIKit

/// The production surface for every canonical task scope.
///
/// This intentionally lives inside Plan rather than becoming a sixth root.
/// `TaskExecutionStore` supplies every row and count, and selection routes to
/// the same task editor used by project, Home, search, and deep links.
struct TaskExecutionLibraryView: View {
    @Bindable var store: TaskExecutionStore
    let batchCoordinator: TaskBatchMutationCoordinator
    let projectRepository: any ProjectRepositoryProtocol
    let sectionRepository: (any SectionRepositoryProtocol)?
    let tagRepository: any TagRepositoryProtocol
    let onOpenTask: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTaskIDs: Set<UUID> = []
    @State private var projects: [Project] = []
    @State private var sectionsByProjectID: [UUID: [ProjectSectionDefinition]] = [:]
    @State private var tags: [TagDefinition] = []
    @State private var isApplyingBatch = false
    @State private var revision = 0
    @State private var change = FolioListSidekick.Change.updated
    @State private var batchReceipt: TaskBatchReceipt?
    @State private var batchError: String?
    @State private var destructiveMutation: TaskBatchMutation?
    @State private var showsMove = false
    /// The newest move. A batch change replaces it, and it replaces theirs.
    @State private var moveResult: MoveResult?
    @Environment(\.moveTasks) private var moves

    var body: some View {
        List(selection: $selectedTaskIDs) {
            Section {
                HStack(spacing: 12) {
                    if let total = store.counts[.all], let completed = store.counts[.completed] {
                        FolioListSidekick(
                            size: 40, openCount: max(0, total - completed), totalCount: total,
                            revision: revision, change: change
                        )
                        .accessibilityHidden(true)
                    }
                    Picker("Task view", selection: $store.query.scope) {
                        ForEach(TaskExecutionQuery.Scope.allCases, id: \.self) { scope in
                            Text(scope.titleWithCount(store.counts[scope]))
                                .tag(scope)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("plan.taskLibrary.scope")
                }
                .listRowBackground(Color(SemanticColorTokens.foundationSurfaceSolid))
            }

            switch store.state {
            case .loading where store.tasks.isEmpty:
                Section {
                    HStack {
                        Spacer()
                        ProgressView("Loading…")
                        Spacer()
                    }
                    .frame(minHeight: 88)
                }
            case .empty:
                Section {
                    StatusSurface(
                        state: .empty,
                        title: store.query.scope.emptyTitle,
                        message: store.query.scope.emptyDetail
                    )
                    .frame(maxWidth: .infinity, minHeight: 180)
                }
            case .failed(let message):
                Section {
                    ContentUnavailableView {
                        Label("Couldn’t load tasks", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(message).foregroundColor(Color(SemanticColorTokens.inkSecondary))
                    } actions: {
                        Button("Try again") { Task { await store.load() } }
                    }
                    .frame(maxWidth: .infinity, minHeight: 180)
                }
            case .permissionDenied:
                Section {
                    StatusSurface(
                        state: .unavailable,
                        title: String(localized: "Couldn’t load tasks"),
                        message: String(localized: "Try again later.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 180)
                }
            case .stale(let lastUpdatedAt):
                taskRows
                Section {
                    Label(
                        "Updated \(lastUpdatedAt.formatted(date: .omitted, time: .shortened))",
                        systemImage: "clock.arrow.circlepath"
                    )
                    .font(.footnote)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
            case .loaded, .loading:
                taskRows
            }
        }
        .listStyle(.insetGrouped)
        // The warm canvas and surface, not the system grouped greys: the list
        // was pure white on a paper app in light and pure black in dark.
        .scrollContentBackground(.hidden)
        .background { GrainedCanvas() }
        .navigationTitle("Tasks")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                EditButton()
                    .accessibilityIdentifier("plan.taskLibrary.select")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selectedTaskIDs.isEmpty == false {
                TaskExecutionBatchActionBar(
                    selectionCount: selectedTaskIDs.count,
                    scope: store.query.scope,
                    tags: tags,
                    projects: projects,
                    sectionsByProjectID: sectionsByProjectID,
                    isApplyingBatch: isApplyingBatch,
                    applyBatch: applyBatch,
                    move: { showsMove = true },
                    destructiveMutation: $destructiveMutation
                )
            } else if let batchReceipt {
                undoBar(receiptSummary(batchReceipt)) { undoBatch(batchReceipt) }
            } else if let moveResult, let message = moveResult.receiptText {
                undoBar(message) { undoMove(moveResult) }
            }
        }
        .moveSheet(taskIDs: selectedTaskIDs.sorted { $0.uuidString < $1.uuidString }, isPresented: $showsMove) { result in
            moveResult = result
            batchReceipt = nil
            selectedTaskIDs.removeAll()
            Task { await store.load() }
        }
        .task {
            async let loadTasks: Void = store.load()
            async let loadChoices: Void = loadBatchChoices()
            _ = await (loadTasks, loadChoices)
        }
        .onChange(of: store.query) {
            selectedTaskIDs.removeAll()
            Task { await store.load() }
        }
        .refreshable { await store.load() }
        .onReceive(NotificationCenter.default.publisher(for: .homeTaskMutation).receive(on: RunLoop.main)) { event in
            guard !isApplyingBatch, let payload = HomeTaskMutationPayload(notification: event) else { return }
            let reason: FolioListSidekick.Change = switch payload.reason {
            case .created: .created
            case .completed: .completed
            case .reopened: .reopened
            case .deleted: .removed
            default: .updated
            }
            Task { await reloadAfterChange(reason) }
        }
        .alert(
            "Couldn’t update tasks",
            isPresented: Binding(
                get: { batchError != nil },
                set: { if $0 == false { batchError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { batchError = nil }
        } message: {
            Text(batchError ?? "")
        }
        .confirmationDialog(
            destructiveTitle,
            isPresented: Binding(
                get: { destructiveMutation != nil },
                set: { if $0 == false { destructiveMutation = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let destructiveMutation {
                Button(destructiveActionTitle, role: .destructive) {
                    applyBatch(destructiveMutation)
                    self.destructiveMutation = nil
                }
            }
            Button("Cancel", role: .cancel) { destructiveMutation = nil }
        } message: {
            Text("You can undo this.")
        }
        .accessibilityIdentifier("plan.taskLibrary")
    }

    @ViewBuilder
    private var taskRows: some View {
        Section(store.query.scope.sectionTitle) {
            ForEach(store.tasks) { task in
                Button {
                    onOpenTask(task.id)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: store.query.scope == .completed ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(
                                store.query.scope == .completed
                                    ? Color(SemanticColorTokens.foundationSageInk)
                                    : Color(SemanticColorTokens.inkSecondary)
                            )
                        VStack(alignment: .leading, spacing: 4) {
                            Text(task.title)
                                .font(.body.weight(.medium))
                                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                                .multilineTextAlignment(.leading)
                            Text(taskMetadata(task))
                                .font(.caption)
                                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tag(task.id)
                .accessibilityHint("Opens the task")
                .accessibilityAction(
                    named: selectedTaskIDs.contains(task.id)
                        ? "Deselect"
                        : "Select"
                ) {
                    if selectedTaskIDs.contains(task.id) {
                        selectedTaskIDs.remove(task.id)
                    } else {
                        selectedTaskIDs.insert(task.id)
                    }
                }
                .accessibilityIdentifier("plan.taskLibrary.task.\(task.id.uuidString)")
                .listRowBackground(Color(SemanticColorTokens.foundationSurfaceSolid))
            }
        }
    }

    private func undoBar(_ message: String, undo: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color(SemanticColorTokens.foundationSageInk))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Spacer()
            Button("Undo", action: undo)
                .font(.subheadline.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .disabled(isApplyingBatch)
                .accessibilityIdentifier("plan.taskLibrary.batch.undo")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(SemanticColorTokens.foundationSurfaceRaised))
        .overlay(alignment: .top) { Divider() }
    }

    private var destructiveTitle: String {
        switch destructiveMutation {
        case .archive: String(localized: "Archive selected tasks?")
        case .delete: String(localized: "Delete selected tasks?")
        default: String(localized: "Apply to selected tasks?")
        }
    }

    private var destructiveActionTitle: String {
        switch destructiveMutation {
        case .archive: String(localized: "Archive")
        case .delete: String(localized: "Delete")
        default: String(localized: "Apply")
        }
    }

    private func reloadAfterChange(_ reason: FolioListSidekick.Change) async {
        let previous = store.lastUpdatedAt
        await store.load()
        guard previous != store.lastUpdatedAt else { return }
        switch store.state {
        case .loaded, .empty:
            change = reason
            revision &+= 1
        default:
            break
        }
    }

    private func applyBatch(_ mutation: TaskBatchMutation) {
        let taskIDs = selectedTaskIDs
        guard taskIDs.isEmpty == false, isApplyingBatch == false else { return }
        isApplyingBatch = true
        Task {
            do {
                let receipt = try await batchCoordinator.apply(
                    TaskBatchMutationRequest(
                        taskIDs: taskIDs,
                        mutation: mutation,
                        source: "plan.task-library"
                    )
                )
                batchReceipt = receipt
                moveResult = nil
                selectedTaskIDs.removeAll()
                let reason: FolioListSidekick.Change = switch mutation {
                case .setCompletion(let completed): completed ? .completed : .reopened
                case .archive, .delete: .removed
                default: .updated
                }
                await reloadAfterChange(reason)
            } catch {
                batchError = error.localizedDescription
            }
            isApplyingBatch = false
        }
    }

    private func undoBatch(_ receipt: TaskBatchReceipt) {
        guard isApplyingBatch == false else { return }
        isApplyingBatch = true
        Task {
            do {
                try await batchCoordinator.undo(receipt)
                batchReceipt = nil
                await reloadAfterChange(.updated)
            } catch {
                batchError = error.localizedDescription
            }
            isApplyingBatch = false
        }
    }

    private func undoMove(_ result: MoveResult) {
        guard let moves, isApplyingBatch == false else { return }
        isApplyingBatch = true
        Task {
            if await moves.undo(result) {
                moveResult = nil
                await store.load()
            } else {
                batchError = String(localized: "Couldn’t undo. Try again.")
            }
            isApplyingBatch = false
        }
    }

    private func receiptSummary(_ receipt: TaskBatchReceipt) -> String {
        let count = receipt.before.count
        return count == 1 ? String(localized: "Updated 1 task") : String(localized: "Updated \(count) tasks")
    }

    private func loadBatchChoices() async {
        async let loadedProjects = withCheckedContinuation {
            (continuation: CheckedContinuation<[Project], Never>) in
            projectRepository.fetchAllProjects { result in
                continuation.resume(returning: (try? result.get()) ?? [])
            }
        }
        async let loadedTags = withCheckedContinuation {
            (continuation: CheckedContinuation<[TagDefinition], Never>) in
            tagRepository.fetchAll { result in
                continuation.resume(returning: (try? result.get()) ?? [])
            }
        }
        projects = await loadedProjects
            .filter { $0.isArchived == false }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        tags = await loadedTags
            .sorted {
                if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        guard let sectionRepository else {
            sectionsByProjectID = [:]
            return
        }
        var loadedSections: [UUID: [ProjectSectionDefinition]] = [:]
        for project in projects {
            let values = await withCheckedContinuation {
                (continuation: CheckedContinuation<[ProjectSectionDefinition], Never>) in
                sectionRepository.fetchSections(projectID: project.id) { result in
                    continuation.resume(returning: (try? result.get()) ?? [])
                }
            }
            loadedSections[project.id] = values.sorted { $0.sortOrder < $1.sortOrder }
        }
        sectionsByProjectID = loadedSections
    }

    private func taskMetadata(_ task: PlanningTaskSummary) -> String {
        var values: [String] = []
        if let day = task.metadata.planningDay?.startDate() {
            values.append(day.formatted(date: .abbreviated, time: .omitted))
        }
        if let due = task.dueDate {
            values.append("Due \(due.formatted(date: .abbreviated, time: .omitted))")
        }
        if let estimate = task.estimatedDuration {
            let minutes = max(1, Int((estimate / 60).rounded()))
            values.append(LifeBoardDuration.text(minutes: minutes))
        }
        if task.dependenciesReady == false { values.append(String(localized: "Waiting on another task")) }
        return values.isEmpty ? String(localized: "No date or estimate") : values.joined(separator: " · ")
    }
}

private extension TaskExecutionQuery.Scope {
    func titleWithCount(_ count: Int?) -> String {
        guard let count else { return sectionTitle }
        return "\(sectionTitle) (\(count))"
    }

    var sectionTitle: String {
        switch self {
        case .inbox: "Inbox"
        case .today: "Today"
        case .upcoming: "Upcoming"
        case .waiting: "Waiting"
        case .someday: "Someday"
        case .completed: "Completed"
        case .all: "All"
        }
    }

    var emptyTitle: String {
        switch self {
        case .inbox: String(localized: "Inbox clear")
        case .today: String(localized: "Nothing planned today")
        case .upcoming: String(localized: "Nothing upcoming")
        case .waiting: String(localized: "Nothing waiting")
        case .someday: String(localized: "Nothing in Someday")
        case .completed: String(localized: "No completed tasks")
        case .all: String(localized: "No tasks yet")
        }
    }

    var emptyDetail: String {
        switch self {
        // The title says it; a body line would only restate it.
        case .inbox, .today, .upcoming, .waiting, .someday, .completed, .all: ""
        }
    }

    var emptySymbol: String {
        switch self {
        case .inbox: "tray"
        case .today: "sun.max"
        case .upcoming: "calendar"
        case .waiting: "hourglass"
        case .someday: "sparkles"
        case .completed: "checkmark.circle"
        case .all: "checklist"
        }
    }
}
