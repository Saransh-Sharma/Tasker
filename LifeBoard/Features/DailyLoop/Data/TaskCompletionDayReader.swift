import Foundation

/// The tasks finished on one day, read from the task definitions themselves.
///
/// A completion touches `updatedAt`, so asking for rows updated since the day
/// began is a bounded superset of what was finished in it.
struct TaskCompletionDayReader: DayCloseCompletionReading {
    let tasks: any TaskDefinitionRepositoryProtocol

    func completions(on day: DateInterval) async throws -> [DayCloseCompletionMark] {
        let query = TaskDefinitionQuery(includeCompleted: true, updatedAfter: day.start)
        let touched: [TaskDefinition] = try await withCheckedThrowingContinuation { continuation in
            tasks.fetchAll(query: query) { continuation.resume(with: $0) }
        }
        var marks: [DayCloseCompletionMark] = []
        for task in touched where task.isComplete {
            // Half-open: midnight belongs to the day it starts, not to both.
            guard let completedAt = task.dateCompleted,
                  completedAt >= day.start, completedAt < day.end else { continue }
            marks.append(DayCloseCompletionMark(id: task.id, title: task.title, completedAt: completedAt))
        }
        return marks.sorted { $0.completedAt < $1.completedAt }
    }
}
