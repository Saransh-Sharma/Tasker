import Foundation
import LifeBoardDomain
import LifeBoardUI

/// Which rows of a proposal can be applied, which are checked, and what the
/// button says about them.
enum EvaProposalSelection {
    static func canApply(_ card: EvaProposalCard) -> Bool {
        card.commandIndexes.isEmpty == false && card.riskLevel == .safe
    }

    static func rows(in cards: [EvaProposalCard]) -> [EvaProposalCard] {
        cards.filter(canApply)
    }

    static func leftovers(in cards: [EvaProposalCard]) -> [EvaProposalCard] {
        cards.filter { canApply($0) == false }
    }

    /// The suggested rows, cut to what one tap may apply.
    static func suggested(in cards: [EvaProposalCard]) -> Set<UUID> {
        let suggested = rows(in: cards).filter(\.isSelectedByDefault)
        guard suggested.isEmpty == false else { return [] }
        if case .allowed = EvaProposalApplyGate.validate(selectedCards: suggested) {
            return Set(suggested.map(\.id))
        }
        return Set(suggested.prefix(limit).map(\.id))
    }

    /// `EvaProposalApplyGate` takes more only when every row is a plain move.
    static let limit = 4

    static func countTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "1 change") : String(localized: "\(count) changes")
    }

    static func applyTitle(_ count: Int) -> String {
        count == 0 ? String(localized: "Apply") : String(localized: "Apply \(count)")
    }

    static func receipt(_ count: Int) -> String {
        count == 1 ? String(localized: "1 change applied") : String(localized: "\(count) changes applied")
    }

    /// Why the button is off, or `nil` when the checked rows can be applied.
    static func limitFact(for selected: [EvaProposalCard]) -> String? {
        guard selected.count > limit,
              case .blocked = EvaProposalApplyGate.validate(selectedCards: selected) else { return nil }
        return String(localized: "Up to \(limit) at a time")
    }
}

/// "No time → Today 11:00 AM, 30 min": what a row changes, as facts.
enum EvaProposalDiff {
    static let arrow = " → "

    static func text(
        for card: EvaProposalCard,
        override: EvaProposalCardOverride? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        guard var after = card.after else { return card.subtitle }
        if let start = override?.scheduledStartAt {
            after.scheduledStartAt = start
            after.dueDate = start
        }
        if let duration = override?.estimatedDuration { after.estimatedDuration = duration }

        let length = after.estimatedDuration.map { LifeBoardDuration.text(seconds: $0) }
        let day = when(after, now: now, calendar: calendar)
        if card.kind == .create {
            let place = [day ?? String(localized: "Inbox"), length].compactMap { $0 }.joined(separator: ", ")
            return String(localized: "New") + arrow + place
        }
        if let day {
            let place = [day, length].compactMap { $0 }.joined(separator: ", ")
            guard let before = card.before else { return place }
            return (when(before, now: now, calendar: calendar) ?? String(localized: "No time")) + arrow + place
        }
        if let length {
            guard let before = card.before else { return length }
            return (before.estimatedDuration.map { LifeBoardDuration.text(seconds: $0) } ?? String(localized: "No length"))
                + arrow + length
        }
        if let before = card.before, before.title != after.title { return before.title + arrow + after.title }
        return card.subtitle
    }

    /// Adds where each task stands now, and the day a "move to" lands on.
    static func filling(
        _ cards: [EvaProposalCard],
        commands: [AssistantCommand],
        currentTasks: [UUID: TaskDefinition]
    ) -> [EvaProposalCard] {
        cards.map { card in
            guard let index = card.commandIndexes.first, commands.indices.contains(index),
                  let taskID = taskID(of: commands[index]) else { return card }
            var filled = card
            if filled.before == nil, let task = currentTasks[taskID] {
                filled.before = snapshot(task)
            }
            if filled.after == nil, let day = targetDay(of: commands[index]) {
                filled.after = EvaTaskCardSnapshot(
                    taskID: taskID, title: card.title, iconSymbolName: nil, placement: "Task",
                    dueDate: day, scheduledStartAt: nil, scheduledEndAt: nil, estimatedDuration: nil
                )
            }
            return filled
        }
    }

    static func currentTasks(for commands: [AssistantCommand]) async -> [UUID: TaskDefinition] {
        let ids = Set(commands.compactMap(taskID(of:)))
        guard ids.isEmpty == false, let repository = LLMContextRepositoryFactory.taskReadModelRepository else { return [:] }
        let tasks: [TaskDefinition] = await withCheckedContinuation { continuation in
            repository.fetchTasks(query: TaskReadQuery(includeCompleted: false, limit: 2_000)) { result in
                continuation.resume(returning: (try? result.get())?.tasks ?? [])
            }
        }
        return Dictionary(tasks.filter { ids.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func when(_ snapshot: EvaTaskCardSnapshot, now: Date, calendar: Calendar) -> String? {
        if let start = snapshot.scheduledStartAt,
           TaskScheduleNormalizer.isDateOnly(start, calendar: calendar) == false {
            return day(start, now: now, calendar: calendar) + " " + EvaEmptyStateFacts.clock(start, calendar: calendar)
        }
        return (snapshot.scheduledStartAt ?? snapshot.dueDate).map { day($0, now: now, calendar: calendar) }
    }

    private static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let today = calendar.startOfDay(for: now)
        let offset = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
        let style = Date.FormatStyle(
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        )
        return switch offset {
        case 0: String(localized: "Today")
        case 1: String(localized: "Tomorrow")
        case -1: String(localized: "Yesterday")
        case 2..<7: date.formatted(style.weekday(.abbreviated))
        default: date.formatted(style.month(.abbreviated).day())
        }
    }

    private static func snapshot(_ task: TaskDefinition) -> EvaTaskCardSnapshot {
        EvaTaskCardSnapshot(
            taskID: task.id, title: task.title, iconSymbolName: task.iconSymbolName, placement: "Task",
            dueDate: task.dueDate, scheduledStartAt: task.scheduledStartAt, scheduledEndAt: task.scheduledEndAt,
            estimatedDuration: task.estimatedDuration, updatedAt: task.updatedAt, stepIDs: task.subtasks
        )
    }

    private static func targetDay(of command: AssistantCommand) -> Date? {
        switch command {
        case .deferTask(_, let targetDate, _): targetDate
        case .updateTask(_, _, let dueDate): dueDate
        default: nil
        }
    }

    static func taskID(of command: AssistantCommand) -> UUID? {
        switch command {
        case .createTask, .createScheduledTask, .createInboxTask: nil
        case .restoreTask(let id, _, _, _, _, _): id
        case .restoreTaskSnapshot(let snapshot): snapshot.id
        case .deleteTask(let id), .completeTask(let id): id
        case .updateTask(let id, _, _): id
        case .setTaskCompletion(let id, _, _): id
        case .moveTask(let id, _): id
        case .updateTaskSchedule(let id, _, _, _, _): id
        case .updateTaskFields(let id, _, _, _, _, _, _, _, _): id
        case .deferTask(let id, _, _): id
        case .dropTaskFromToday(let id, _, _): id
        }
    }
}
