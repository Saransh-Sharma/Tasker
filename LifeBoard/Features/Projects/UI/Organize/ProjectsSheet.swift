import Foundation
import Observation
import SwiftUI

/// The active projects behind Plan's "Projects".
@MainActor
@Observable
final class ProjectsSheetStore {
    enum Phase: Equatable { case loading, ready, failed }

    private(set) var phase: Phase = .loading
    private(set) var projects: [Project] = []
    /// Every name in use, templates and archived projects included.
    private(set) var takenNames: [String] = []
    private(set) var failure: String?

    @ObservationIgnored private let repository: any ProjectRepositoryProtocol
    @ObservationIgnored private let onOpenProject: @MainActor (UUID) -> Void

    init(repository: any ProjectRepositoryProtocol, onOpenProject: @escaping @MainActor (UUID) -> Void) {
        self.repository = repository
        self.onOpenProject = onOpenProject
    }

    func load() async {
        do {
            let all: [Project] = try await withCheckedThrowingContinuation { continuation in
                repository.fetchAllProjects { continuation.resume(with: $0) }
            }
            takenNames = all.map(\.name)
            projects = all
                .filter { $0.isArchived == false && $0.isInbox == false }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            phase = .ready
        } catch {
            logError(event: "projects_sheet_unavailable", message: "Could not load projects", fields: ["error": String(describing: error)])
            if phase != .ready { phase = .failed }
        }
    }

    func open(_ id: UUID) { onOpenProject(id) }

    /// The new project's id, or nil when it was not saved.
    func add(named name: String) async -> UUID? {
        let useCase = ManageProjectsUseCase(projectRepository: repository)
        let result: Result<Project, ProjectError> = await withCheckedContinuation { continuation in
            useCase.createProject(request: CreateProjectRequest(name: name.trimmingCharacters(in: .whitespacesAndNewlines))) {
                continuation.resume(returning: $0)
            }
        }
        switch result {
        case .success(let project):
            failure = nil
            return project.id
        case .failure(let error):
            failure = if case .duplicateName = error {
                String(localized: "That name is already used.")
            } else {
                String(localized: "Couldn’t add project. Try again.")
            }
            return nil
        }
    }
}

/// Open a project, name a new one, or start one from a template.
struct ProjectsSheet: View {
    let templates: ProjectTemplateInstantiationService
    let taskCounts: [UUID: Int]
    let onCreated: (ProjectTemplateCreationReceipt) -> Void
    @State private var store: ProjectsSheetStore
    @State private var showsTemplates = false
    @Environment(\.dismiss) private var dismiss

    init(
        repository: any ProjectRepositoryProtocol,
        templates: ProjectTemplateInstantiationService,
        taskCounts: [UUID: Int],
        onCreated: @escaping (ProjectTemplateCreationReceipt) -> Void,
        onOpenProject: @escaping @MainActor (UUID) -> Void
    ) {
        self.templates = templates
        self.taskCounts = taskCounts
        self.onCreated = onCreated
        _store = State(initialValue: ProjectsSheetStore(repository: repository, onOpenProject: onOpenProject))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .padding(16)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
            }
            .background { GrainedCanvas() }
            .navigationTitle("Projects")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .escapeCancels { dismiss() }
        .task { await store.load() }
        .sheet(isPresented: $showsTemplates) {
            ProjectTemplatePicker(service: templates, takenNames: store.takenNames) { receipt in
                showsTemplates = false
                onCreated(receipt)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("projects.sheet")
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .loading:
            ProgressView("Loading…").frame(maxWidth: .infinity, minHeight: 120)
        case .failed:
            StatusSurface(
                state: .recoverableError,
                title: String(localized: "Couldn’t load projects"),
                message: "",
                actionTitle: String(localized: "Try again"),
                action: { Task { await store.load() } }
            )
        case .ready:
            VStack(alignment: .leading, spacing: 16) {
                projectList.taskEditorSurface()
                newProject.taskEditorSurface()
            }
        }
    }

    @ViewBuilder
    private var projectList: some View {
        if store.projects.isEmpty {
            Text("No projects")
                .lifeboardFont(.support)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(store.projects, id: \.id) { project in
                    OpenRow(
                        title: project.name,
                        metadata: ProjectOrganizeCopy.taskCount(taskCounts[project.id] ?? 0),
                        accessibilityID: "projects.open.\(project.id.uuidString)",
                        open: { store.open(project.id) },
                        leading: {
                            Image(systemName: project.icon.rawValue)
                                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                                .frame(width: 28)
                                .accessibilityHidden(true)
                        },
                        trailing: {
                            Image(systemName: "chevron.right")
                                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                                .accessibilityHidden(true)
                        }
                    )
                }
            }
        }
    }

    private var newProject: some View {
        VStack(alignment: .leading, spacing: 4) {
            TaskEditorNameField(
                prompt: "New project",
                failure: store.failure ?? String(localized: "Couldn’t add project. Try again."),
                identifier: "projects.new",
                onAdd: { name in
                    guard let id = await store.add(named: name) else { return false }
                    store.open(id)
                    return true
                }
            )
            Button("New from template", systemImage: "folder.badge.plus") {
                Haptic.pick.play()
                showsTemplates = true
            }
            .lifeboardFont(.buttonSmall)
            .frame(minHeight: 44)
            .accessibilityIdentifier("projects.newFromTemplate")
        }
    }
}

extension View {
    /// Plan's door to every project page.
    func projectsSheet(
        isPresented: Binding<Bool>,
        repository: any ProjectRepositoryProtocol,
        templates: ProjectTemplateInstantiationService,
        tasks: [PlanningTaskSummary],
        onCreated: @escaping (ProjectTemplateCreationReceipt) -> Void,
        onOpenProject: @escaping @MainActor (UUID) -> Void
    ) -> some View {
        sheet(isPresented: isPresented) {
            ProjectsSheet(
                repository: repository,
                templates: templates,
                taskCounts: Dictionary(grouping: tasks.compactMap(\.projectID), by: { $0 }).mapValues(\.count),
                onCreated: {
                    isPresented.wrappedValue = false
                    onCreated($0)
                },
                onOpenProject: {
                    isPresented.wrappedValue = false
                    onOpenProject($0)
                }
            )
        }
    }
}
