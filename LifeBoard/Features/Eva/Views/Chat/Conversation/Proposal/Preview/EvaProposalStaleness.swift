import Foundation
import LifeBoardDomain

/// Which rows no longer describe the task they would change. Both the chat's
/// Apply and the day preview ask here, so they never disagree.
enum EvaProposalStaleness {
    /// Reads the open tasks from where each row's "before" came from. That read
    /// is always fresh; the main context can lag a planning change. `nil` when
    /// it could not be read, which is a reason to wait, not to overwrite.
    static func staleIDs(
        in cards: [EvaProposalCard],
        commands: [AssistantCommand] = [],
        repository: (any TaskReadModelRepositoryProtocol)? = LLMContextRepositoryFactory.taskReadModelRepository
    ) async -> Set<UUID>? {
        var missing = Set(cards.compactMap { taskID(of: $0, commands: commands) })
        guard missing.isEmpty == false else { return [] }
        guard let repository else { return nil }
        var tasks: [UUID: TaskDefinition] = [:]
        let pageSize = 2_000
        var offset = 0
        while missing.isEmpty == false {
            let query = TaskReadQuery(includeCompleted: false, limit: pageSize, offset: offset)
            let read: [TaskDefinition]? = await withCheckedContinuation { continuation in
                repository.fetchTasks(query: query) { result in
                    continuation.resume(returning: (try? result.get())?.tasks)
                }
            }
            guard let page = read else { return nil }
            for task in page where missing.remove(task.id) != nil { tasks[task.id] = task }
            if page.count < pageSize { break }
            offset += pageSize
        }
        return staleIDs(in: cards, commands: commands, tasks: tasks)
    }

    /// Rows whose task was deleted, finished or written to since "before".
    /// `tasks` holds the open ones.
    static func staleIDs(
        in cards: [EvaProposalCard],
        commands: [AssistantCommand] = [],
        tasks: [UUID: TaskDefinition]
    ) -> Set<UUID> {
        Set(cards.filter { card in
            guard let id = taskID(of: card, commands: commands) else { return false }
            // A finished task is what this one expects.
            if let change = command(of: card, in: commands), reopens(change) { return false }
            guard let task = tasks[id], task.isComplete == false else { return true }
            return card.before.map { hasChanged(task, since: $0) } ?? false
        }.map(\.id))
    }

    /// "Changed since: Call mom".
    static func note(skipping cards: [EvaProposalCard]) -> String? {
        guard cards.isEmpty == false else { return nil }
        return String(localized: "Changed since: \(cards.map(\.title).joined(separator: ", "))")
    }

    static var nothingApplied: String { String(localized: "Plan changed · nothing applied") }

    private static func hasChanged(_ task: TaskDefinition, since before: EvaTaskCardSnapshot) -> Bool {
        if let stepIDs = before.stepIDs, stepIDs != task.subtasks { return true }
        if let stamp = before.updatedAt, differ(stamp, task.updatedAt) { return true }
        // Cards saved before the stamp have only these to go by.
        return before.title != task.title
            || before.estimatedDuration != task.estimatedDuration
            || differ(before.dueDate, task.dueDate)
            || differ(before.scheduledStartAt, task.scheduledStartAt)
            || differ(before.scheduledEndAt, task.scheduledEndAt)
    }

    private static func differ(_ lhs: Date?, _ rhs: Date?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): false
        // Storage may round a date; a person cannot edit twice in a millisecond.
        case let (lhs?, rhs?): abs(lhs.timeIntervalSince(rhs)) > 0.001
        default: true
        }
    }

    private static func taskID(of card: EvaProposalCard, commands: [AssistantCommand]) -> UUID? {
        guard card.kind != .create else { return nil }
        return card.before?.taskID ?? card.after?.taskID ?? command(of: card, in: commands).flatMap(EvaProposalDiff.taskID)
    }

    private static func command(of card: EvaProposalCard, in commands: [AssistantCommand]) -> AssistantCommand? {
        card.commandIndexes.first.flatMap { commands.indices.contains($0) ? commands[$0] : nil }
    }

    private static func reopens(_ command: AssistantCommand) -> Bool {
        if case .setTaskCompletion(_, false, _) = command { return true }
        return false
    }
}
