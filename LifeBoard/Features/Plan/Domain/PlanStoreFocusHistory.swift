import Foundation

/// Finished focus sessions of the loaded week, with the names of their tasks.
/// Kept apart from the day's blocks: this time is spent, so it is never booked,
/// never free and never in conflict.
struct PlanFocusHistory: Equatable, Sendable {
    var sessions: [FocusSessionV2] = []
    /// By task. A task that is gone has no name here.
    var taskTitles: [UUID: String] = [:]
    /// By time block, for focus that had no task.
    var blockTitles: [UUID: String] = [:]

    /// The sessions a week shows: ended, and under way at some point in it.
    static func sessions(_ all: [FocusSessionV2], from start: Date, to end: Date) -> [FocusSessionV2] {
        all.filter { session in
            guard session.state == .ended, let endedAt = session.endedAt else { return false }
            return session.startedAt < end && endedAt > start
        }
    }

    /// The day's finished focus. A block whose task is gone opens nothing.
    func blocks(on day: PlanningDay, calendar: Calendar = .current) -> [FocusTimelineBlock] {
        FocusTimelineBlock.blocks(from: sessions, on: day, calendar: calendar, title: title(of:)).map { block in
            guard let taskID = block.taskID, taskTitles[taskID] == nil else { return block }
            return FocusTimelineBlock(
                id: block.id,
                taskID: nil,
                timeBlockID: block.timeBlockID,
                title: block.title,
                startAt: block.startAt,
                endAt: block.endAt
            )
        }
    }

    private func title(of session: FocusSessionV2) -> String? {
        session.taskID.flatMap { taskTitles[$0] } ?? session.timeBlockID.flatMap { blockTitles[$0] }
    }
}

extension PlanStore {
    /// Names each session from what was just loaded. Focus often ends with the
    /// task done, and a done task is not in `openTasks`, so those are looked up.
    func focusHistory(
        from all: [FocusSessionV2],
        start: Date,
        end: Date,
        openTasks: [PlanningTaskSummary],
        blocks: [InternalTimeBlock]
    ) async -> PlanFocusHistory {
        let sessions = PlanFocusHistory.sessions(all, from: start, to: end)
        let open = Dictionary(openTasks.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        var titles: [UUID: String] = [:]
        for taskID in Set(sessions.compactMap(\.taskID)) {
            if let title = open[taskID] {
                titles[taskID] = title
            } else {
                titles[taskID] = await finishedTaskTitle(taskID)
            }
        }
        let blockIDs = Set(sessions.compactMap(\.timeBlockID))
        let named = blocks.filter { blockIDs.contains($0.id) }.map { ($0.id, $0.title) }
        return PlanFocusHistory(
            sessions: sessions,
            taskTitles: titles,
            blockTitles: Dictionary(named, uniquingKeysWith: { first, _ in first })
        )
    }

    /// `nil` when the task is gone or could not be read; the block then says
    /// "Focus".
    private func finishedTaskTitle(_ id: UUID) async -> String? {
        guard let repository = workspaceTaskRepository else { return nil }
        let task = try? await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<TaskDefinition?, any Error>) in
            repository.fetchTaskDefinition(id: id) { continuation.resume(with: $0) }
        }
        return task?.title
    }
}
