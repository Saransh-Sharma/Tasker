import Foundation

struct OverdueTriageSuggestion {
    let envelope: AssistantCommandEnvelope
    let summaryLines: [String]
}

struct OverdueTriageService {
    /// Executes buildSuggestion.
    func buildSuggestion(from overdueTasks: [TaskDefinition], now: Date = Date()) -> OverdueTriageSuggestion? {
        let openOverdue = overdueTasks.filter { !$0.isComplete }
        guard openOverdue.count >= 3 else { return nil }

        let calendar = Calendar.current
        let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        let nextWeek = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 7, to: now) ?? now)

        var commands: [AssistantCommand] = []
        var movedToNextWeek = 0
        var movedToTomorrow = 0
        var keptToday = 0

        for task in openOverdue {
            switch task.priority {
            case .none, .low:
                commands.append(.deferTask(taskID: task.id, targetDate: nextWeek, reason: .needsReview))
                movedToNextWeek += 1
            case .high:
                commands.append(.deferTask(taskID: task.id, targetDate: tomorrow, reason: .needsReview))
                movedToTomorrow += 1
            case .max:
                keptToday += 1
            }
        }

        guard commands.isEmpty == false else { return nil }

        let summary = [
            movedToNextWeek > 0
                ? (movedToNextWeek == 1 ? String(localized: "Move 1 task to next week") : String(localized: "Move \(movedToNextWeek) tasks to next week"))
                : nil,
            movedToTomorrow > 0
                ? (movedToTomorrow == 1 ? String(localized: "Move 1 task to tomorrow") : String(localized: "Move \(movedToTomorrow) tasks to tomorrow"))
                : nil,
            keptToday > 0
                ? (keptToday == 1 ? String(localized: "Keep 1 task today") : String(localized: "Keep \(keptToday) tasks today"))
                : nil
        ].compactMap { $0 }

        return OverdueTriageSuggestion(
            envelope: AssistantCommandEnvelope(
                schemaVersion: 2,
                commands: commands,
                rationaleText: String(localized: "Keeps the most important work today.")
            ),
            summaryLines: summary
        )
    }
}
