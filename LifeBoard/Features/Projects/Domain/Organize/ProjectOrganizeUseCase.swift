import Foundation

/// A deleted section and the tasks that were in it.
struct SectionDeletion: Equatable, Sendable {
    let section: ProjectSectionDefinition
    let taskIDs: [UUID]
    /// Open tasks, the ones the project page lists.
    let keptCount: Int
}

/// A deleted tag and the tasks that carried it.
struct TagDeletion: Equatable, Sendable {
    let tag: TagDefinition
    let taskIDs: [UUID]
    let keptCount: Int
}

/// A project's sections and the app's tags, each with its open tasks.
struct ProjectOrganization: Equatable, Sendable {
    var sections: [ProjectSectionDefinition] = []
    var tags: [TagDefinition] = []
    var taskCounts: [UUID: Int] = [:]
}

/// Sections and tags: made, renamed, deleted and put back.
/// Deleting either one never deletes a task.
struct ProjectOrganizeUseCase: Sendable {
    let sections: ManageSectionsUseCase?
    let tags: ManageTagsUseCase
    let tasks: any TaskDefinitionRepositoryProtocol
    let tagLinks: (any TaskTagLinkRepositoryProtocol)?
    let planning: any PlanningRepository

    func organization(projectID: UUID) async throws -> ProjectOrganization {
        let projectSections = try await sectionList(projectID: projectID)
        let allTags: [TagDefinition] = try await repositoryValue { tags.list(completion: $0) }
        let open = try await openTasks(in: allTasks())
        var counts: [UUID: Int] = [:]
        for task in open {
            if let sectionID = task.sectionID { counts[sectionID, default: 0] += 1 }
            for tagID in Set(task.tagIDs) { counts[tagID, default: 0] += 1 }
        }
        return ProjectOrganization(
            sections: projectSections.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) },
            tags: allTags.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending },
            taskCounts: counts
        )
    }

    // MARK: Sections

    func createSection(named name: String, projectID: UUID) async throws -> ProjectSectionDefinition {
        guard let sections else { throw ProjectOrganizeError.unavailable }
        let name = try ProjectNames.clean(name)
        let existing = try await sectionList(projectID: projectID)
        try requireFree(name, among: existing.map(\.name))
        let last = existing.map(\.sortOrder).max() ?? -1
        return try await repositoryValue {
            sections.create(projectID: projectID, name: name, sortOrder: last + 1, completion: $0)
        }
    }

    func renameSection(_ id: UUID, projectID: UUID, to name: String) async throws -> ProjectSectionDefinition {
        guard let sections else { throw ProjectOrganizeError.unavailable }
        let name = try ProjectNames.clean(name)
        let others = try await sectionList(projectID: projectID).filter { $0.id != id }
        try requireFree(name, among: others.map(\.name))
        return try await repositoryValue {
            sections.rename(id: id, projectID: projectID, name: name, completion: $0)
        }
    }

    /// Moves the section's tasks to the project's top level, then deletes it.
    func deleteSection(_ id: UUID, projectID: UUID) async throws -> SectionDeletion {
        guard let sections else { throw ProjectOrganizeError.unavailable }
        guard let section = try await sectionList(projectID: projectID).first(where: { $0.id == id }) else {
            throw ProjectOrganizeError.notFound
        }
        let members = try await allTasks().filter { $0.sectionID == id }
        let kept = try await openTasks(in: members).count
        var moved: [UUID] = []
        do {
            for task in members {
                try await setSection(nil, on: task.id)
                moved.append(task.id)
            }
            let _: Void = try await repositoryValue { sections.delete(id: id, completion: $0) }
        } catch {
            for taskID in moved { try await setSection(id, on: taskID) }
            throw error
        }
        return SectionDeletion(section: section, taskIDs: members.map(\.id), keptCount: kept)
    }

    /// Tasks deleted, moved to another project or filed elsewhere since stay as they are.
    func undo(_ deletion: SectionDeletion) async throws {
        guard let sections else { throw ProjectOrganizeError.unavailable }
        let section = deletion.section
        let _: ProjectSectionDefinition = try await repositoryValue { sections.restore(section, completion: $0) }
        let members = Set(deletion.taskIDs)
        for task in try await allTasks()
        where members.contains(task.id) && task.projectID == section.projectID && task.sectionID == nil {
            try await setSection(section.id, on: task.id)
        }
    }

    // MARK: Tags

    func createTag(named name: String) async throws -> TagDefinition {
        let name = try ProjectNames.clean(name)
        let existing: [TagDefinition] = try await repositoryValue { tags.list(completion: $0) }
        try requireFree(name, among: existing.map(\.name))
        return try await repositoryValue { tags.create(name: name, color: nil, icon: nil, completion: $0) }
    }

    func renameTag(_ id: UUID, to name: String) async throws -> TagDefinition {
        try await tags.rename(id: id, to: name)
    }

    /// Takes the tag off every task, then deletes it.
    func deleteTag(_ id: UUID) async throws -> TagDeletion {
        let existing: [TagDefinition] = try await repositoryValue { tags.list(completion: $0) }
        guard let tag = existing.first(where: { $0.id == id }) else { throw ProjectOrganizeError.notFound }
        let tagged = try await allTasks().filter { $0.tagIDs.contains(id) }
        let kept = try await openTasks(in: tagged).count
        var changed: [TaskDefinition] = []
        do {
            for task in tagged {
                changed.append(task)
                try await setTags(task.tagIDs.filter { $0 != id }, on: task.id)
            }
            let _: Void = try await repositoryValue { tags.delete(id: id, completion: $0) }
        } catch {
            for task in changed { try await setTags(task.tagIDs, on: task.id) }
            throw error
        }
        return TagDeletion(tag: tag, taskIDs: tagged.map(\.id), keptCount: kept)
    }

    /// Other tags added or removed since stay as they are.
    func undo(_ deletion: TagDeletion) async throws {
        let tag = deletion.tag
        let restored: TagDefinition = try await repositoryValue { tags.restore(tag, completion: $0) }
        let members = Set(deletion.taskIDs)
        for task in try await allTasks()
        where members.contains(task.id) && task.tagIDs.contains(restored.id) == false {
            try await setTags(task.tagIDs + [restored.id], on: task.id)
        }
    }

    // MARK: Storage

    private func requireFree(_ name: String, among names: [String]) throws {
        if names.contains(where: { ProjectNames.matches($0, name) }) { throw ProjectOrganizeError.nameTaken }
    }

    private func sectionList(projectID: UUID) async throws -> [ProjectSectionDefinition] {
        guard let sections else { return [] }
        return try await repositoryValue { sections.list(projectID: projectID, completion: $0) }
    }

    private func allTasks() async throws -> [TaskDefinition] {
        try await repositoryValue { tasks.fetchAll(completion: $0) }
    }

    /// Not done, and not deleted: a deleted task keeps its row for Undo.
    private func openTasks(in candidates: [TaskDefinition]) async throws -> [TaskDefinition] {
        let open = candidates.filter { $0.isComplete == false }
        guard open.isEmpty == false else { return [] }
        let deleted = Set(
            try await planning.fetchTaskMetadata(taskIDs: Set(open.map(\.id)))
                .filter { $0.unscheduledDisposition == .deleted }
                .map(\.taskID)
        )
        return open.filter { deleted.contains($0.id) == false }
    }

    private func setSection(_ sectionID: UUID?, on taskID: UUID) async throws {
        let request = UpdateTaskDefinitionRequest(id: taskID, sectionID: sectionID, clearSection: sectionID == nil)
        let _: TaskDefinition = try await repositoryValue { tasks.update(request: request, completion: $0) }
    }

    private func setTags(_ tagIDs: [UUID], on taskID: UUID) async throws {
        let request = UpdateTaskDefinitionRequest(id: taskID, tagIDs: tagIDs)
        let _: TaskDefinition = try await repositoryValue { tasks.update(request: request, completion: $0) }
        guard let tagLinks else { return }
        let _: Void = try await repositoryValue {
            tagLinks.replaceTagLinks(taskID: taskID, tagIDs: tagIDs, completion: $0)
        }
    }
}
