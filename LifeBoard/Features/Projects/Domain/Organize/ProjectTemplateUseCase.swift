import Foundation

/// Everything one template stores, so saving and deleting can both be undone.
struct ProjectTemplateRecord: Equatable, Sendable {
    let project: Project
    let sections: [ProjectSectionDefinition]
    let tasks: [TaskDefinition]
    let planning: [PlanningTaskMetadata]
}

struct ProjectTemplateSummary: Equatable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let taskCount: Int
}

/// Saves a project as a template, and renames or deletes one.
/// `ProjectTemplateInstantiationService` makes the new project from it.
///
/// A template is an archived project whose `templateId` is its own id. A project
/// made from a template points at that template instead, so archiving it never
/// puts the person's own tasks within reach of "Delete template".
struct ProjectTemplateUseCase: Sendable {
    let projects: any ProjectRepositoryProtocol
    let sections: (any SectionRepositoryProtocol)?
    let tasks: any TaskDefinitionRepositoryProtocol
    let dependencyLinks: (any TaskDependencyRepositoryProtocol)?
    let planning: any PlanningRepository

    func templates() async throws -> [ProjectTemplateSummary] {
        let templates = try await allProjects().filter(Self.isTemplate)
        guard templates.isEmpty == false else { return [] }
        let all: [TaskDefinition] = try await repositoryValue { tasks.fetchAll(completion: $0) }
        let counts = Dictionary(grouping: all, by: \.projectID).mapValues(\.count)
        return templates
            .map { ProjectTemplateSummary(id: $0.id, name: $0.name, taskCount: counts[$0.id] ?? 0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Keeps the sections and the open tasks: titles, estimates, steps and
    /// order. No date, reminder, repeat or note goes in.
    func save(projectID: UUID, now: Date = Date()) async throws -> ProjectTemplateRecord {
        let all = try await allProjects()
        guard let source = all.first(where: { $0.id == projectID }) else { throw ProjectOrganizeError.notFound }
        let sourceSections = try await sectionList(projectID: projectID)
        let sourceTasks = try await openTasks(projectID: projectID)

        let templateID = UUID()
        let sectionIDs = Dictionary(uniqueKeysWithValues: sourceSections.map { ($0.id, UUID()) })
        let taskIDs = Dictionary(uniqueKeysWithValues: sourceTasks.map { ($0.id, UUID()) })
        let project = Project(
            id: templateID,
            lifeAreaID: source.lifeAreaID,
            name: ProjectNames.template(for: source.name, taken: all.map(\.name)),
            createdDate: now,
            modifiedDate: now,
            color: source.color,
            icon: source.icon,
            priority: source.priority,
            isArchived: true,
            templateId: templateID
        )
        try project.validate()
        let record = ProjectTemplateRecord(
            project: project,
            sections: sourceSections.compactMap { section in
                sectionIDs[section.id].map {
                    ProjectSectionDefinition(id: $0, projectID: templateID, name: section.name, sortOrder: section.sortOrder, createdAt: now, updatedAt: now)
                }
            },
            tasks: sourceTasks.compactMap { task in
                taskIDs[task.id].map {
                    Self.copy(task, id: $0, into: project, sectionIDs: sectionIDs, taskIDs: taskIDs, at: now)
                }
            },
            // Archived, so the copies never read as work to do.
            planning: sourceTasks.enumerated().compactMap { index, task in
                taskIDs[task.id].map {
                    PlanningTaskMetadata(taskID: $0, unscheduledDisposition: .archived, pinOrder: index, updatedAt: now)
                }
            }
        )
        try await write(record)
        return record
    }

    func rename(_ id: UUID, to name: String) async throws {
        let name = try ProjectNames.clean(name)
        let all = try await allProjects()
        guard var template = all.first(where: { $0.id == id && Self.isTemplate($0) }) else {
            throw ProjectOrganizeError.notFound
        }
        if all.contains(where: { $0.id != id && ProjectNames.matches($0.name, name) }) {
            throw ProjectOrganizeError.nameTaken
        }
        template.name = name
        try template.validate()
        let renamed = template
        let _: Project = try await repositoryValue { projects.updateProject(renamed, completion: $0) }
    }

    func delete(_ id: UUID) async throws -> ProjectTemplateRecord {
        guard let template = try await allProjects().first(where: { $0.id == id && Self.isTemplate($0) }) else {
            throw ProjectOrganizeError.notFound
        }
        let templateTasks = try await taskList(projectID: id)
        let record = ProjectTemplateRecord(
            project: template,
            sections: try await sectionList(projectID: id),
            tasks: templateTasks,
            planning: try await planning.fetchTaskMetadata(taskIDs: Set(templateTasks.map(\.id)))
        )
        do {
            try await remove(record)
        } catch {
            try? await write(record)
            throw error
        }
        return record
    }

    /// Undo for `delete`.
    func restore(_ record: ProjectTemplateRecord) async throws { try await write(record) }

    /// Undo for `save`.
    func discard(_ record: ProjectTemplateRecord) async throws { try await remove(record) }

    static func isTemplate(_ project: Project) -> Bool { project.isArchived && project.templateId == project.id }

    // MARK: Storage

    private func write(_ record: ProjectTemplateRecord) async throws {
        // Still there when a delete stopped part way; the rest is written by id.
        if try await allProjects().contains(where: { $0.id == record.project.id }) == false {
            let _: Project = try await repositoryValue { projects.createProject(record.project, completion: $0) }
        }
        do {
            if let sections {
                for section in record.sections {
                    let _: ProjectSectionDefinition = try await repositoryValue { sections.create(section, completion: $0) }
                }
            }
            for task in record.tasks {
                let _: TaskDefinition = try await repositoryValue { tasks.create(task, completion: $0) }
            }
            if let dependencyLinks {
                for task in record.tasks where task.dependencies.isEmpty == false {
                    let _: Void = try await repositoryValue {
                        dependencyLinks.replaceDependencies(taskID: task.id, dependencies: task.dependencies, completion: $0)
                    }
                }
            }
            if record.planning.isEmpty == false { try await planning.saveTaskMetadata(record.planning) }
        } catch {
            try? await remove(record)
            throw error
        }
    }

    private func remove(_ record: ProjectTemplateRecord) async throws {
        for task in record.tasks {
            if let dependencyLinks, task.dependencies.isEmpty == false {
                let _: Void = try await repositoryValue {
                    dependencyLinks.replaceDependencies(taskID: task.id, dependencies: [], completion: $0)
                }
            }
            let _: Void = try await repositoryValue { tasks.delete(id: task.id, completion: $0) }
        }
        if let sections {
            for section in record.sections {
                let _: Void = try await repositoryValue { sections.delete(id: section.id, completion: $0) }
            }
        }
        // `false`: anything filed here since goes to Inbox, never away.
        let _: Void = try await repositoryValue {
            projects.deleteProject(withId: record.project.id, deleteTasks: false, completion: $0)
        }
    }

    private func allProjects() async throws -> [Project] {
        try await repositoryValue { projects.fetchAllProjects(completion: $0) }
    }

    private func sectionList(projectID: UUID) async throws -> [ProjectSectionDefinition] {
        guard let sections else { return [] }
        return try await repositoryValue { sections.fetchSections(projectID: projectID, completion: $0) }
    }

    private func taskList(projectID: UUID) async throws -> [TaskDefinition] {
        try await repositoryValue { tasks.fetchAll(query: TaskDefinitionQuery(projectID: projectID), completion: $0) }
    }

    /// In the order the project page lists them. A repeating task counts once.
    private func openTasks(projectID: UUID) async throws -> [TaskDefinition] {
        let open = try await taskList(projectID: projectID).filter { $0.isComplete == false }
        let metadata = Dictionary(
            try await planning.fetchTaskMetadata(taskIDs: Set(open.map(\.id))).map { ($0.taskID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var series: Set<UUID> = []
        return open
            .filter {
                let disposition = metadata[$0.id]?.unscheduledDisposition
                return disposition != .deleted && disposition != .archived
            }
            .sorted {
                (metadata[$0.id]?.pinOrder ?? .max, $0.id.uuidString)
                    < (metadata[$1.id]?.pinOrder ?? .max, $1.id.uuidString)
            }
            .filter { task in task.recurrenceSeriesID.map { series.insert($0).inserted } ?? true }
    }

    private static func copy(
        _ source: TaskDefinition,
        id: UUID,
        into project: Project,
        sectionIDs: [UUID: UUID],
        taskIDs: [UUID: UUID],
        at now: Date
    ) -> TaskDefinition {
        TaskDefinition(
            id: id,
            projectID: project.id,
            projectName: project.name,
            iconSymbolName: source.iconSymbolName,
            lifeAreaID: project.lifeAreaID,
            sectionID: source.sectionID.flatMap { sectionIDs[$0] },
            parentTaskID: source.parentTaskID.flatMap { taskIDs[$0] },
            title: source.title,
            priority: source.priority,
            type: source.type,
            energy: source.energy,
            category: source.category,
            context: source.context,
            dateAdded: now,
            isEveningTask: source.isEveningTask,
            // A blocker left out of the template would stop it being used.
            dependencies: source.dependencies.compactMap { link in
                taskIDs[link.dependsOnTaskID].map {
                    TaskDependencyLinkDefinition(taskID: id, dependsOnTaskID: $0, kind: link.kind, createdAt: now)
                }
            },
            estimatedDuration: source.estimatedDuration,
            planningBucket: .later,
            createdAt: now,
            updatedAt: now
        )
    }
}
