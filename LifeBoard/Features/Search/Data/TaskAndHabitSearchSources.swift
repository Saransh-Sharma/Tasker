import Foundation
import LifeBoardDomain

/// Tasks, finished ones included, found by the engine behind `HomeSearchState`.
struct TaskSearchSource: SearchSource {
    let kind = SearchKind.task
    let find: @Sendable (_ text: String) async throws -> [TaskDefinition]

    func hits(for query: SearchQuery) async throws -> [SearchHit] {
        try await find(query.text).map { task in
            SearchHit(
                kind: .task,
                recordID: task.id.uuidString,
                title: task.title,
                fact: SearchFacts.task(task),
                // The engine matched it; what it matched on may be its notes.
                rank: query.rank(title: task.title, body: [task.details], isDone: task.isComplete)
                    ?? (task.isComplete ? .doneBody : .body),
                route: .taskDetail(task.id)
            )
        }
    }
}

/// The engine only answers habit commands ("Habits to pick up"), not typed
/// text, so habits are matched here.
struct HabitSearchSource: SearchSource {
    let kind = SearchKind.habit
    let habits: @Sendable () async throws -> [HabitLibraryRow]

    func hits(for query: SearchQuery) async throws -> [SearchHit] {
        try await habits().compactMap { habit in
            guard let rank = query.rank(title: habit.title, body: [habit.notes]) else { return nil }
            return SearchHit(
                kind: .habit,
                recordID: habit.habitID.uuidString,
                title: habit.title,
                fact: SearchFacts.habit(habit),
                rank: rank,
                route: .habitDetail(habit.habitID)
            )
        }
    }
}
