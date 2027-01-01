import SwiftUI
import SwiftData
import UIKit
import VisionKit

struct ProjectRouteView: View {
    private enum DisplayMode: String, CaseIterable {
        case list = "List"
        case board = "Board"
    }

    let id: UUID
    let dependencies: PlanFeatureDependencies
    let router: AppRouter
    @State private var state: RouteLoadState<ProjectExecutionSnapshot> = .loading
    @State private var displayMode: DisplayMode = .list
    @State private var addingStep = false
    @State private var comparingTemplate = false
    @State private var revision = 0
    @State private var change = FolioListSidekick.Change.updated
    @State private var loadGeneration = 0
    @State private var showsMilestoneComposer = false
    @State private var milestoneTitle = ""
    @State private var lastReceiptID: UUID?
    @State private var taskBatchReceipt: TaskBatchReceipt?
    @State private var archivedProjectSnapshot: Project?
    @State private var organizeRequest: ProjectOrganizeRequest?

    var body: some View {
        EntityRouteScaffold(title: "Project", systemImage: "folder", state: state) { tasks in
            VStack(alignment: .leading, spacing: 16) {
                projectHeader(tasks)
                if !tasks.milestones.isEmpty { milestones(tasks) }
                if tasks.tasks.isEmpty {
                    if !tasks.isArchived {
                        if addingStep {
                            TaskEditorNameField(
                                prompt: "Step name",
                                failure: String(localized: "Couldn’t save the step. Try again."),
                                identifier: "project.task.first",
                                takesFocus: true,
                                onAdd: { await addStep($0, to: tasks) }
                            )
                            .taskEditorSurface()
                        } else {
                            Button(tasks.completedTaskCount == 0 ? "Add first step" : "Add next step", systemImage: "plus") {
                                addingStep = true
                            }
                            .accessibilityIdentifier("project.task.addFirst")
                            .frame(minHeight: 44)
                        }
                    }
                } else {
                    OptionRail(
                        "Project view",
                        selection: $displayMode,
                        values: Array(DisplayMode.allCases),
                        identifierPrefix: "project.displayMode",
                        title: { $0.rawValue }
                    )
                    .accessibilityIdentifier("project.mode")

                    ProjectTaskListSection(
                        snapshot: tasks,
                        projectID: id,
                        displaysBoard: displayMode != .list,
                        router: router,
                        move: { task, offset in
                            Task { await move(task, offset: offset, snapshot: tasks) }
                        },
                        moveToSection: { task, sectionID in
                            Task { await moveToSection(task, sectionID: sectionID, snapshot: tasks) }
                        }
                    )
                }
            }
        }
        .task(id: id) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .homeTaskMutation).receive(on: RunLoop.main)) { event in
            guard let payload = HomeTaskMutationPayload(notification: event),
                  [payload.previousProjectID, payload.newProjectID, payload.affectedProjectID].contains(id) else { return }
            let reason: FolioListSidekick.Change = switch payload.reason {
            case .created: .created
            case .completed: .completed
            case .reopened: .reopened
            case .deleted: .removed
            default: .updated
            }
            Task { await load(after: reason) }
        }
        .projectOrganizer($organizeRequest, projectID: id, dependencies: dependencies) {
            // One receipt at a time: the newest change is the one Undo reverses.
            (lastReceiptID, taskBatchReceipt, archivedProjectSnapshot) = (nil, nil, nil)
            await load()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Add milestone", systemImage: "flag") {
                        milestoneTitle = ""
                        showsMilestoneComposer = true
                    }
                    Button("Sections and tags", systemImage: "tag") { organizeRequest = .sectionsAndTags }
                    if case .loaded(let project) = state, !project.isArchived {
                        Button("Apply template", systemImage: "rectangle.stack.badge.plus") { comparingTemplate = true }
                            .accessibilityIdentifier("project.template.compare")
                    }
                    Button("Save as template", systemImage: "folder.badge.plus") { organizeRequest = .saveAsTemplate }
                    Button("Open in Plan", systemImage: "calendar") { router.select(.plan) }
                    Button("Archive project", systemImage: "archivebox") {
                        Task { await archiveProject() }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Project actions")
            }
        }
        .sheet(isPresented: $comparingTemplate, onDismiss: {
            Task { await load(after: .created) }
        }) {
            ProjectTemplateComparison(
                projectID: id,
                service: ProjectTemplateUseCase(
                    projects: dependencies.projectRepository, sections: dependencies.sectionRepository,
                    tasks: dependencies.taskDefinitionRepository, dependencyLinks: dependencies.taskDependencyRepository,
                    planning: dependencies.planningRepository
                )
            )
        }
        .sheet(isPresented: $showsMilestoneComposer) {
            NavigationStack {
                Form {
                    TextField("Milestone", text: $milestoneTitle, prompt: Text("Milestone").foregroundColor(Color(SemanticColorTokens.inkSecondary)))
                    Text("Milestones don’t appear in Today.")
                        .font(.caption)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                }
                // The warm canvas behind the grouped list, not the system's pure white
                // (light) or pure black (dark) grouped background.
                .scrollContentBackground(.hidden)
                .background { GrainedCanvas() }
                .navigationTitle("New milestone")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showsMilestoneComposer = false }
                            .keyboardShortcut(.cancelAction)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            Task { await saveMilestone() }
                        }
                        .disabled(milestoneTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if lastReceiptID != nil
                || taskBatchReceipt != nil
                || archivedProjectSnapshot != nil {
                HStack {
                    Text(projectReceiptMessage)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("Undo") { Task { await undoLastProjectAction() } }
                        .font(.subheadline.weight(.bold))
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 52)
                .lifeBoardClaySurface(.floating, cornerRadius: Radius.pill)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
    }

    private func addStep(_ name: String, to snapshot: ProjectExecutionSnapshot) async -> Bool {
        guard !snapshot.isArchived, snapshot.projectID == id else { return false }
        let request = CreateTaskDefinitionRequest(title: name, projectID: id, projectName: snapshot.name)
        do {
            let _: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
                dependencies.taskDefinitionRepository.create(request: request) { continuation.resume(with: $0) }
            }
            addingStep = false
            await load(after: .created)
            return true
        } catch {
            return false
        }
    }

    private func load(after reason: FolioListSidekick.Change = .updated) async {
        loadGeneration &+= 1
        let generation = loadGeneration
        do {
            async let sections = fetchSections()
            async let milestones = dependencies.projectMilestoneRepository.milestones(projectID: id)
            guard let snapshot = try await dependencies.taskExecutionProjection.projectSnapshot(
                projectID: id,
                completedTaskCount: 0,
                sections: sections,
                milestones: milestones
            ) else {
                if generation == loadGeneration { state = .missing }
                return
            }
            guard generation == loadGeneration else { return }
            if case .loaded(let prior) = state,
               prior.totalTaskCount != snapshot.totalTaskCount || prior.tasks.count != snapshot.tasks.count {
                change = reason
                revision &+= 1
            }
            state = .loaded(snapshot)
        } catch {
            if generation == loadGeneration { state = .failed(error.localizedDescription) }
        }
    }

    private func projectHeader(_ snapshot: ProjectExecutionSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                if !snapshot.isArchived {
                    FolioListSidekick(
                        size: 40, openCount: snapshot.tasks.count, totalCount: snapshot.totalTaskCount,
                        revision: revision, change: change
                    )
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(snapshot.name)
                        .font(.title2.weight(.semibold))
                    Text(projectStatus(snapshot))
                        .font(.subheadline)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
                Spacer()
                if let fraction = snapshot.completionFraction {
                    Text("\(Int((fraction * 100).rounded()))%")
                        .font(.title3.monospacedDigit().weight(.semibold))
                }
            }
            if let fraction = snapshot.completionFraction {
                ProgressView(value: fraction)
                    .tint(Color(SemanticColorTokens.foundationSageInk))
            }
            if let next = snapshot.nextAction {
                Button {
                    router.push(.taskDetail(next.id))
                } label: {
                    HStack {
                        Label(next.title, systemImage: "arrow.right.circle.fill")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .taskEditorSurface()
    }

    private func milestones(_ snapshot: ProjectExecutionSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Milestones", systemImage: "flag")
                    .font(.headline)
                Spacer()
                Button("Add", systemImage: "plus") {
                    milestoneTitle = ""
                    showsMilestoneComposer = true
                }
                .tint(Color(SemanticColorTokens.foundationSunInk))
                .frame(minHeight: 44)
                .font(.subheadline.weight(.semibold))
            }
            if snapshot.milestones.isEmpty {
                Text("No milestones yet")
                    .font(.subheadline)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            } else {
                ForEach(snapshot.milestones) { milestone in
                    HStack(spacing: 12) {
                        Button {
                            Task { await toggleMilestone(milestone) }
                        } label: {
                            Image(systemName: milestone.isComplete ? "checkmark.circle.fill" : "circle")
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            milestone.isComplete ? "Mark \(milestone.title) incomplete" : "Complete \(milestone.title)"
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(milestone.title)
                                .strikethrough(milestone.isComplete)
                            if let target = milestone.targetDay?.startDate() {
                                Text(target.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption)
                                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                            }
                        }
                        Spacer()
                    }
                }
            }
        }
        .taskEditorSurface()
    }

    private func fetchSections() async throws -> [ProjectSectionDefinition] {
        guard let repository = dependencies.sectionRepository else { return [] }
        return try await withCheckedThrowingContinuation { continuation in
            repository.fetchSections(projectID: id) { continuation.resume(with: $0) }
        }
    }

    private func saveMilestone() async {
        let title = milestoneTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.isEmpty == false else { return }
        do {
            let existing = try await dependencies.projectMilestoneRepository.milestones(projectID: id)
            try await dependencies.projectMilestoneRepository.saveMilestone(
                ProjectMilestone(projectID: id, title: title, sortOrder: existing.count)
            )
            showsMilestoneComposer = false
            await load()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func toggleMilestone(_ milestone: ProjectMilestone) async {
        var changed = milestone
        changed.completedAt = milestone.isComplete ? nil : Date()
        do {
            try await dependencies.projectMilestoneRepository.saveMilestone(changed)
            await load()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func move(
        _ task: PlanningTaskSummary,
        offset: Int,
        snapshot: ProjectExecutionSnapshot
    ) async {
        var ordered = ProjectTaskListSection.ordered(snapshot)
        guard
            let source = ordered.firstIndex(where: { $0.id == task.id }),
            ordered.indices.contains(source + offset)
        else { return }
        ordered.swapAt(source, source + offset)
        let mutations = ordered.enumerated().map { index, item in
            var after = item.metadata
            after.pinOrder = index
            after.updatedAt = Date()
            return PlanMutation.saveTaskMetadata(before: item.metadata, after: after)
        }
        do {
            let receipt = try await dependencies.planningRepository.prepare(
                .batch(mutations),
                source: "project.manual-order.\(id.uuidString)",
                summary: "Reordered \(snapshot.name)"
            )
            try await dependencies.planningRepository.apply(receiptID: receipt.id)
            lastReceiptID = receipt.id
            taskBatchReceipt = nil
            archivedProjectSnapshot = nil
            await load()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func archiveProject() async {
        do {
            let project = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Project?, any Error>) in
                dependencies.projectRepository.fetchProject(withId: id) {
                    continuation.resume(with: $0)
                }
            }
            guard var project else { return }
            archivedProjectSnapshot = project
            project.isArchived = true
            project.status = .onHold
            project.modifiedDate = Date()
            _ = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Project, any Error>) in
                dependencies.projectRepository.updateProject(project) {
                    continuation.resume(with: $0)
                }
            }
            lastReceiptID = nil
            taskBatchReceipt = nil
            await load()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func undoLastProjectAction() async {
        do {
            if let taskBatchReceipt {
                try await dependencies.taskBatchMutationCoordinator.undo(taskBatchReceipt)
                self.taskBatchReceipt = nil
            }
            if let receiptID = lastReceiptID {
                try await dependencies.planningRepository.undo(receiptID: receiptID)
                lastReceiptID = nil
            }
            if let project = archivedProjectSnapshot {
                _ = try await withCheckedThrowingContinuation {
                    (continuation: CheckedContinuation<Project, any Error>) in
                    dependencies.projectRepository.updateProject(project) {
                        continuation.resume(with: $0)
                    }
                }
                archivedProjectSnapshot = nil
            }
            await load()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func moveToSection(
        _ task: PlanningTaskSummary,
        sectionID: UUID?,
        snapshot: ProjectExecutionSnapshot
    ) async {
        guard snapshot.sectionIDByTaskID[task.id] != sectionID else { return }
        do {
            taskBatchReceipt = try await dependencies.taskBatchMutationCoordinator.apply(
                TaskBatchMutationRequest(
                    taskIDs: [task.id],
                    mutation: .move(
                        projectID: id,
                        projectName: snapshot.name,
                        sectionID: sectionID
                    ),
                    source: "project.section-move.\(id.uuidString)"
                )
            )
            lastReceiptID = nil
            archivedProjectSnapshot = nil
            await load()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private var projectReceiptMessage: String {
        if archivedProjectSnapshot != nil { return String(localized: "Project archived") }
        if taskBatchReceipt != nil { return String(localized: "Task moved") }
        return String(localized: "Project reordered")
    }

    private func projectStatus(_ snapshot: ProjectExecutionSnapshot) -> String {
        if snapshot.isArchived { return String(localized: "Archived") }
        if snapshot.isBlocked { return String(localized: "Blocked · no task ready") }
        if let milestone = snapshot.nextMilestone { return String(localized: "Next milestone: \(milestone.title)") }
        if snapshot.tasks.isEmpty && snapshot.completedTaskCount == 0 { return String(localized: "No tasks") }
        return String(localized: "\(snapshot.completedTaskCount) done")
    }

}


private struct ProjectTemplateComparison: View {
    let projectID: UUID
    let service: ProjectTemplateUseCase
    @Environment(\.dismiss) private var dismiss
    @State private var templates: [ProjectTemplateSummary] = []
    @State private var selection: UUID?
    @State private var review: ProjectTemplateChanges?
    @State private var loading = true
    @State private var applying = false
    @State private var issue: String?
    @State private var retry = 0

    var body: some View {
        NavigationStack {
            List {
                if let issue {
                    Section {
                        Text(issue)
                        Button("Review again") { retry += 1 }.disabled(loading || applying)
                    }
                }
                if loading {
                    ProgressView("Checking steps…")
                } else if let review {
                    comparison(review)
                } else if selection == nil && issue == nil {
                    if templates.isEmpty {
                        Text("Save a project as a template to reuse its steps.")
                    }
                    ForEach(templates) { template in
                        Button {
                            selection = template.id
                        } label: {
                            LabeledContent(template.name, value: "\(template.taskCount)")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { GrainedCanvas() }
            .navigationTitle(review?.source.name ?? String(localized: "Apply template"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(applying)
                }
                if selection != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Templates") { selection = nil }.disabled(applying)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let review, !review.isEmpty, issue == nil {
                    Button(applying ? "Applying…" : "Apply changes") {
                        guard !applying else { return }
                        applying = true
                        Task { await apply(review) }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(applying || loading)
                    .accessibilityIdentifier("project.template.apply")
                    .padding(.bottom, 12)
                }
            }
            .interactiveDismissDisabled(applying)
            .task(id: "\(selection?.uuidString ?? "all")-\(retry)") { await refresh() }
        }
    }

    @ViewBuilder
    private func comparison(_ change: ProjectTemplateChanges) -> some View {
        if change.isEmpty {
            Text("No new steps or sections.")
        }
        if !change.newSections.isEmpty {
            Section("New sections") {
                ForEach(change.newSections, id: \.id) { Text($0.name) }
            }
        }
        if !change.additions.isEmpty {
            Section("New steps") {
                ForEach(change.additions) { Label($0.title, systemImage: "plus") }
            }
        }
        if !change.linkRepairs.isEmpty {
            Section("Finish linking") {
                ForEach(change.linkRepairs) { Label($0.title, systemImage: "link") }
            }
        }
        if !change.kept.isEmpty {
            Section("Kept in this project") {
                ForEach(change.kept) { task in
                    Label(task.title, systemImage: task.isComplete ? "checkmark.circle.fill" : "circle")
                }
            }
        }
    }

    private func refresh() async {
        let id = selection
        issue = nil
        loading = true
        review = nil
        defer { if !Task.isCancelled { loading = false } }
        do {
            if let id {
                let value = try await service.previewChanges(templateID: id, projectID: projectID)
                guard !Task.isCancelled, selection == id else { return }
                review = value
            } else {
                let values = try await service.templates()
                guard !Task.isCancelled else { return }
                templates = values
            }
        } catch {
            if !Task.isCancelled { issue = String(localized: "Couldn’t load this template.") }
        }
    }

    private func apply(_ change: ProjectTemplateChanges) async {
        defer { applying = false }
        do {
            try await service.applyChanges(change)
            dismiss()
        } catch {
            review = nil
            issue = String(localized: "Couldn’t finish. Review what’s left before trying again.")
        }
    }
}
