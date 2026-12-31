import Foundation
import Observation

/// A section, tag or template as one row: its name and how many tasks it has.
struct ProjectNameItem: Identifiable, Equatable {
    let id: UUID
    let name: String
    let taskCount: Int
}

/// What "Sections and tags" shows and changes. Every deletion leaves a receipt
/// with Undo, on the sheet and on the project page once the sheet has closed.
@MainActor
@Observable
final class ProjectOrganizeStore {
    enum Phase: Equatable { case loading, ready, failed }

    private(set) var phase: Phase = .loading
    private(set) var sections: [ProjectNameItem] = []
    private(set) var tags: [ProjectNameItem] = []
    private(set) var templates: [ProjectNameItem] = []
    /// Why the last change was not saved. Cleared by the next one that is.
    private(set) var failure: String?
    /// The same for a new name, shown under the field it was typed in.
    private(set) var newNameFailure: String?
    private(set) var isSavingTemplate = false
    let receipts = UndoReceipts()

    @ObservationIgnored private let projectID: UUID
    @ObservationIgnored private let organize: ProjectOrganizeUseCase
    @ObservationIgnored private let templateUseCase: ProjectTemplateUseCase
    /// The project page reloads after a saved change.
    @ObservationIgnored private let onChanged: @MainActor () async -> Void

    init(
        projectID: UUID,
        organize: ProjectOrganizeUseCase,
        templates: ProjectTemplateUseCase,
        onChanged: @escaping @MainActor () async -> Void
    ) {
        self.projectID = projectID
        self.organize = organize
        templateUseCase = templates
        self.onChanged = onChanged
    }

    convenience init(
        projectID: UUID,
        dependencies: PlanFeatureDependencies,
        onChanged: @escaping @MainActor () async -> Void
    ) {
        self.init(
            projectID: projectID,
            organize: ProjectOrganizeUseCase(
                sections: dependencies.sectionRepository.map { ManageSectionsUseCase(repository: $0) },
                tags: ManageTagsUseCase(repository: dependencies.tagRepository),
                tasks: dependencies.taskDefinitionRepository,
                tagLinks: dependencies.taskTagLinkRepository,
                planning: dependencies.planningRepository
            ),
            templates: ProjectTemplateUseCase(
                projects: dependencies.projectRepository,
                sections: dependencies.sectionRepository,
                tasks: dependencies.taskDefinitionRepository,
                dependencyLinks: dependencies.taskDependencyRepository,
                planning: dependencies.planningRepository
            ),
            onChanged: onChanged
        )
    }

    func load() async {
        do {
            let organization = try await organize.organization(projectID: projectID)
            let saved = try await templateUseCase.templates()
            let counts = organization.taskCounts
            sections = organization.sections.map { .init(id: $0.id, name: $0.name, taskCount: counts[$0.id] ?? 0) }
            tags = organization.tags.map { .init(id: $0.id, name: $0.name, taskCount: counts[$0.id] ?? 0) }
            templates = saved.map { .init(id: $0.id, name: $0.name, taskCount: $0.taskCount) }
            phase = .ready
        } catch {
            log(error)
            if phase != .ready { phase = .failed }
        }
    }

    // MARK: Sections

    func addSection(named name: String) async -> Bool {
        await change(or: String(localized: "Couldn’t add section. Try again."), isNewName: true) {
            _ = try await self.organize.createSection(named: name, projectID: self.projectID)
        }
    }

    func renameSection(_ id: UUID, to name: String) async -> Bool {
        await change(or: String(localized: "Couldn’t rename section. Try again.")) {
            _ = try await self.organize.renameSection(id, projectID: self.projectID, to: name)
        }
    }

    func deleteSection(_ id: UUID) async {
        await change(or: String(localized: "Couldn’t delete section. Try again.")) {
            let deletion = try await self.organize.deleteSection(id, projectID: self.projectID)
            self.receipts.offer(ProjectOrganizeCopy.sectionDeleted(kept: deletion.keptCount)) { [organize, weak self] in
                await self?.change(or: ProjectOrganizeCopy.undoFailure) { try await organize.undo(deletion) } ?? false
            }
        }
    }

    // MARK: Tags

    func addTag(named name: String) async -> Bool {
        await change(or: String(localized: "Couldn’t add tag. Try again."), isNewName: true) {
            _ = try await self.organize.createTag(named: name)
        }
    }

    func renameTag(_ id: UUID, to name: String) async -> Bool {
        await change(or: String(localized: "Couldn’t rename tag. Try again.")) {
            _ = try await self.organize.renameTag(id, to: name)
        }
    }

    func deleteTag(_ id: UUID) async {
        await change(or: String(localized: "Couldn’t delete tag. Try again.")) {
            let deletion = try await self.organize.deleteTag(id)
            self.receipts.offer(ProjectOrganizeCopy.tagDeleted(kept: deletion.keptCount)) { [organize, weak self] in
                await self?.change(or: ProjectOrganizeCopy.undoFailure) { try await organize.undo(deletion) } ?? false
            }
        }
    }

    // MARK: Templates

    @discardableResult
    func saveAsTemplate() async -> Bool {
        guard isSavingTemplate == false else { return false }
        isSavingTemplate = true
        defer { isSavingTemplate = false }
        return await change(or: String(localized: "Couldn’t save template. Try again.")) {
            let record = try await self.templateUseCase.save(projectID: self.projectID)
            self.receipts.offer(ProjectOrganizeCopy.templateSaved(tasks: record.tasks.count)) { [templateUseCase, weak self] in
                await self?.change(or: ProjectOrganizeCopy.undoFailure) { try await templateUseCase.discard(record) } ?? false
            }
        }
    }

    func renameTemplate(_ id: UUID, to name: String) async -> Bool {
        await change(or: String(localized: "Couldn’t rename template. Try again.")) {
            try await self.templateUseCase.rename(id, to: name)
        }
    }

    func deleteTemplate(_ id: UUID) async {
        await change(or: String(localized: "Couldn’t delete template. Try again.")) {
            let record = try await self.templateUseCase.delete(id)
            self.receipts.offer(String(localized: "Template deleted")) { [templateUseCase, weak self] in
                await self?.change(or: ProjectOrganizeCopy.undoFailure) { try await templateUseCase.restore(record) } ?? false
            }
        }
    }

    /// Saves, then refreshes the sheet and the page behind it.
    @discardableResult
    private func change(or message: String, isNewName: Bool = false, _ work: @MainActor () async throws -> Void) async -> Bool {
        do {
            try await work()
        } catch {
            log(error)
            let reason = (error as? ProjectOrganizeError) == .nameTaken
                ? String(localized: "That name is already used.")
                : message
            if isNewName { newNameFailure = reason } else { failure = reason }
            Haptic.fail.play()
            return false
        }
        failure = nil
        newNameFailure = nil
        Haptic.commit.play()
        await load()
        await onChanged()
        return true
    }

    private func log(_ error: any Error) {
        logError(event: "project_organize_unsaved", message: "Could not organize a project", fields: ["error": String(describing: error)])
    }
}

enum ProjectOrganizeCopy {
    static var undoFailure: String { String(localized: "Couldn’t undo. Try again.") }

    static func sectionDeleted(kept: Int) -> String {
        switch kept {
        case 0: String(localized: "Section deleted")
        case 1: String(localized: "Section deleted · 1 task kept")
        default: String(localized: "Section deleted · \(kept) tasks kept")
        }
    }

    static func tagDeleted(kept: Int) -> String {
        switch kept {
        case 0: String(localized: "Tag deleted")
        case 1: String(localized: "Tag deleted · 1 task kept")
        default: String(localized: "Tag deleted · \(kept) tasks kept")
        }
    }

    static func templateSaved(tasks: Int) -> String {
        tasks == 0 ? String(localized: "Template saved") : String(localized: "Template saved · \(taskCount(tasks))")
    }

    static func taskCount(_ count: Int) -> String {
        switch count {
        case 0: String(localized: "No tasks")
        case 1: String(localized: "1 task")
        default: String(localized: "\(count) tasks")
        }
    }
}
