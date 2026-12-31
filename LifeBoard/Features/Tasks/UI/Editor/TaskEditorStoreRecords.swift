import Foundation

/// The records the editor makes beside the draft: steps, tags and projects.
/// Each returns false when it was not saved, and the caller keeps the words.
extension TaskEditorStore {
    var storedStepIDs: [UUID] {
        taskCandidates
            .filter { $0.parentTaskID == taskID }
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            .map(\.id)
    }

    var steps: [TaskDefinition] {
        draft.task.subtasks.compactMap { id in taskCandidates.first { $0.id == id } }
    }

    /// Tasks this one could be a step of: not itself, nor anything under it.
    var parentCandidates: [TaskDefinition] {
        let parents = Dictionary(taskCandidates.map { ($0.id, $0.parentTaskID) }, uniquingKeysWith: { first, _ in first })
        let steps = Set(draft.task.subtasks)
        return taskCandidates.filter { candidate in
            var cursor: UUID? = candidate.id
            var visited: Set<UUID> = []
            while let current = cursor, visited.insert(current).inserted {
                if current == taskID || steps.contains(current) { return false }
                cursor = parents[current] ?? nil
            }
            return candidate.isComplete == false || candidate.id == draft.task.parentTaskID
        }
    }

    func addStep(titled title: String) async -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.isEmpty == false else { return false }
        let parent = draft.task
        let request = CreateTaskDefinitionRequest(
            title: title,
            projectID: parent.projectID,
            projectName: parent.projectName,
            lifeAreaID: parent.lifeAreaID,
            sectionID: parent.sectionID,
            parentTaskID: taskID,
            tagIDs: parent.tagIDs,
            type: parent.type,
            energy: parent.energy,
            category: parent.category,
            context: parent.context,
            isEveningTask: parent.type == .evening
        )
        do {
            let step: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
                dependencies.taskDefinitionRepository.create(request: request) { continuation.resume(with: $0) }
            }
            taskCandidates.append(step)
            persistedTask?.subtasks.append(step.id)
            draft.task.subtasks.append(step.id)
            // The earlier Undo knows nothing of this step and would hide it.
            activeReceipt = nil
            return true
        } catch {
            logEditorError("task_editor_step_unsaved", error)
            return false
        }
    }

    func setStep(_ id: UUID, isComplete: Bool) async -> Bool {
        guard var step = taskCandidates.first(where: { $0.id == id }) else { return false }
        step.isComplete = isComplete
        step.dateCompleted = isComplete ? Date() : nil
        step.updatedAt = Date()
        do {
            try await updateTask(step)
            replaceTaskCandidates(with: [step])
            return true
        } catch {
            logEditorError("task_editor_step_completion_unsaved", error)
            return false
        }
    }

    /// Adds the tag to the task, making it first when there is none by that name.
    func addTag(named name: String) async -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty == false else { return false }
        if let existing = tags.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            if draft.task.tagIDs.contains(existing.id) == false { draft.task.tagIDs.append(existing.id) }
            return true
        }
        do {
            let tag: TagDefinition = try await withCheckedThrowingContinuation { continuation in
                dependencies.tagRepository.create(TagDefinition(name: name)) { continuation.resume(with: $0) }
            }
            tags.append(tag)
            draft.task.tagIDs.append(tag.id)
            return true
        } catch {
            logEditorError("task_editor_tag_unsaved", error)
            return false
        }
    }

    /// Files the task in the project, making it first when there is none by that name.
    func addProject(named name: String) async -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty == false else { return false }
        if let existing = projects.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            chooseProject(existing.id)
            return true
        }
        do {
            let new = Project(lifeAreaID: draft.task.lifeAreaID, name: name)
            try new.validate()
            let project: Project = try await withCheckedThrowingContinuation { continuation in
                dependencies.projectRepository.createProject(new) { continuation.resume(with: $0) }
            }
            projects.append(project)
            chooseProject(project.id)
            return true
        } catch {
            logEditorError("task_editor_project_unsaved", error)
            return false
        }
    }

    /// A section belongs to one project, so it goes when the project changes.
    func chooseProject(_ id: UUID) {
        var task = draft.task
        task.projectID = id
        task.projectName = projects.first { $0.id == id }?.name
        if sections.contains(where: { $0.id == task.sectionID && $0.projectID == id }) == false {
            task.sectionID = nil
        }
        draft.task = task
    }

    private func logEditorError(_ event: String, _ error: any Error) {
        logError(event: event, message: "Could not save from the task editor", fields: ["error": String(describing: error)])
    }
}
