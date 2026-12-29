import Foundation

/// What a move did. `receiptID` is the persisted planning receipt; `nil` means
/// every task was already there and nothing was written.
struct MoveResult: Equatable, Sendable {
    let receiptID: UUID?
    let receiptText: String?
    let taskIDs: [UUID]

    static let unchanged = MoveResult(receiptID: nil, receiptText: nil, taskIDs: [])
}

/// The one way a task moves: any number of tasks, one change, one Undo.
///
/// Like Close the day, it commits a single `.batch` through the planning
/// receipt ledger, so the write is one Core Data save and the Undo survives a
/// relaunch. Unlike it, a move also settles the deadline, the time of day and
/// the move count, which live on the task row (`PlanMutation.setTaskMoveState`).
struct MoveTaskUseCase: Sendable {
    static let receiptSource = "task.move"

    private let reader: any MovableTaskReading
    private let ledger: any PlanningMutationRepository
    private let calendar: Calendar

    init(
        reader: any MovableTaskReading,
        ledger: any PlanningMutationRepository,
        calendar: Calendar = .current
    ) {
        self.reader = reader
        self.ledger = ledger
        self.calendar = calendar
    }

    func tasks(ids: [UUID]) async throws -> [MovableTask] {
        try await reader.movableTasks(ids: unique(ids))
    }

    /// Finished tasks, and tasks already there, are left alone.
    func move(taskIDs: [UUID], to destination: MoveDestination, now: Date = Date()) async throws -> MoveResult {
        let destination = destination.resolved(now: now, calendar: calendar)
        let rule = TaskMoveRule(now: now, calendar: calendar)
        var nextStart: Date?
        if case .laterToday(let start) = destination { nextStart = start }

        var mutations: [PlanMutation] = []
        var moved: [UUID] = []
        for task in try await tasks(ids: taskIDs) where task.isComplete == false {
            var target = destination
            if let start = nextStart {
                target = .laterToday(start: start)
                nextStart = start.addingTimeInterval(task.duration)
            }
            let changes = rule.mutations(moving: task, to: target)
            guard changes.isEmpty == false else { continue }
            mutations += changes
            moved.append(task.id)
        }
        let text = destination.receiptText(count: moved.count, now: now, calendar: calendar)
        return try await commit(
            mutations, taskIDs: moved, text: text,
            event: destination == .alreadyDone ? .completed : .rescheduled
        )
    }

    /// The options below the divider, on the same receipt and Undo.
    func perform(_ action: MoveSecondaryAction, taskIDs: [UUID], now: Date = Date()) async throws -> MoveResult {
        let rule = TaskMoveRule(now: now, calendar: calendar)
        let affected = try await tasks(ids: taskIDs).filter {
            $0.isComplete == false && action.changes($0, calendar: calendar)
        }
        return try await commit(
            affected.flatMap { rule.mutations(performing: action, on: $0) },
            taskIDs: affected.map(\.id),
            text: action.receiptText(count: affected.count),
            event: action == .delete ? .deleted : .updated
        )
    }

    func undo(_ result: MoveResult) async throws {
        guard let receiptID = result.receiptID else { return }
        try await ledger.undo(receiptID: receiptID)
        announce(.bulkChanged, taskIDs: result.taskIDs)
    }

    private func commit(
        _ mutations: [PlanMutation],
        taskIDs: [UUID],
        text: String,
        event: HomeTaskMutationEvent
    ) async throws -> MoveResult {
        guard mutations.isEmpty == false else { return .unchanged }
        let receipt = try await ledger.prepare(.batch(mutations), source: Self.receiptSource, summary: text)
        try await ledger.apply(receiptID: receipt.id)
        announce(event, taskIDs: taskIDs)
        return MoveResult(receiptID: receipt.id, receiptText: text, taskIDs: taskIDs)
    }

    /// Home, reminders and widgets reload on this; the ledger alone is silent.
    private func announce(_ event: HomeTaskMutationEvent, taskIDs: [UUID]) {
        let payload = HomeTaskMutationPayload(
            reason: taskIDs.count == 1 ? event : .bulkChanged,
            source: "moveTaskUseCase",
            taskID: taskIDs.count == 1 ? taskIDs.first : nil
        )
        TaskNotificationDispatcher.postOnMain(name: .homeTaskMutation, userInfo: payload.userInfo)
    }

    private func unique(_ ids: [UUID]) -> [UUID] {
        var seen: Set<UUID> = []
        return ids.filter { seen.insert($0).inserted }
    }
}

/// What a move means for one task. Pure, so a batch that decides many tasks at
/// once (Close the day, Start the day) can use the same rule.
struct TaskMoveRule: Sendable {
    let now: Date
    let calendar: Calendar

    /// Empty when the task is already there.
    func mutations(moving task: MovableTask, to destination: MoveDestination) -> [PlanMutation] {
        var after = task
        switch destination.resolved(now: now, calendar: calendar) {
        case .today:
            guard place(&after, on: now) else { return [] }
        case .tomorrow:
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
                  place(&after, on: tomorrow) else { return [] }
        case .day(let date):
            guard place(&after, on: date) else { return [] }
        case .laterToday(let start):
            guard place(&after, at: start) else { return [] }
        case .someday:
            guard task.rests(as: .someday, calendar: calendar) == false else { return [] }
            rest(&after, as: .someday)
            after.state.moveCount += 1
        case .letGo:
            guard task.rests(as: .archived, calendar: calendar) == false else { return [] }
            // Kept and never chased; `.deleted` would lose the record.
            rest(&after, as: .archived)
        case .alreadyDone:
            return task.isComplete ? [] : [.setTaskCompletion(taskID: task.id, before: false, after: true)]
        }
        return difference(from: task, to: after)
    }

    func mutations(performing action: MoveSecondaryAction, on task: MovableTask) -> [PlanMutation] {
        guard action.changes(task, calendar: calendar) else { return [] }
        var after = task
        switch action {
        case .keepAsIs: return []
        case .unschedule:
            after.planning.planningDay = nil
            clearTime(&after)
        case .waiting: after.planning.availability = .waiting
        case .paused: after.planning.availability = .paused
        case .delete:
            after.planning.planningDay = nil
            after.planning.unscheduledDisposition = .deleted
        }
        return difference(from: task, to: after)
    }

    /// Puts the task on a day and keeps its time of day.
    private func place(_ task: inout MovableTask, on date: Date) -> Bool {
        guard task.isPlanned(on: date, calendar: calendar) == false else { return false }
        plan(&task, on: date)
        if let start = task.state.scheduledStartAt {
            let moved = time(of: start, on: date)
            // A time that has already gone by today is no plan.
            if moved >= now {
                let duration = task.duration
                task.state.scheduledStartAt = moved
                task.state.scheduledEndAt = moved.addingTimeInterval(duration)
            } else {
                clearTime(&task)
            }
        }
        if let due = task.state.dueDate {
            let moved = time(of: due, on: date)
            settleDeadline(&task, movingTo: moved >= now ? moved : calendar.startOfDay(for: date))
        }
        return true
    }

    private func place(_ task: inout MovableTask, at start: Date) -> Bool {
        guard task.state.scheduledStartAt != start || task.isPlanned(on: start, calendar: calendar) == false else { return false }
        let duration = task.duration
        plan(&task, on: start)
        task.state.scheduledStartAt = start
        task.state.scheduledEndAt = start.addingTimeInterval(duration)
        task.state.isAllDay = false
        settleDeadline(&task, movingTo: start)
        return true
    }

    private func plan(_ task: inout MovableTask, on date: Date) {
        task.planning.planningDay = PlanningDay(date: date, timeZone: calendar.timeZone, calendar: calendar)
        task.planning.unscheduledDisposition = .inbox
        task.state.moveCount += 1
    }

    /// Off every day. A "must do" or a pin would keep it on top of a list
    /// nobody plans from.
    private func rest(_ task: inout MovableTask, as disposition: UnscheduledDisposition) {
        task.planning.planningDay = nil
        task.planning.unscheduledDisposition = disposition
        task.planning.commitmentLevel = .standard
        task.planning.pinOrder = nil
        clearTime(&task)
    }

    private func clearTime(_ task: inout MovableTask) {
        task.state.scheduledStartAt = nil
        task.state.scheduledEndAt = nil
    }

    /// A deadline still ahead stays; one that has arrived moves along.
    private func settleDeadline(_ task: inout MovableTask, movingTo date: Date) {
        task.state.dueDate = TaskScheduleNormalizer.deadline(
            task.state.dueDate, afterMovingTo: date, now: now, calendar: calendar
        )
    }

    private func time(of source: Date, on day: Date) -> Date {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: source)
        return calendar.date(
            bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: parts.second ?? 0, of: day
        ) ?? calendar.startOfDay(for: day)
    }

    /// The metadata half always goes along, because it stamps `updatedAt`.
    private func difference(from before: MovableTask, to after: MovableTask) -> [PlanMutation] {
        var planning = after.planning
        planning.updatedAt = now
        var mutations: [PlanMutation] = [.saveTaskMetadata(before: before.planning, after: planning)]
        if before.state != after.state {
            mutations.append(.setTaskMoveState(taskID: before.id, before: before.state, after: after.state))
        }
        return mutations
    }
}
