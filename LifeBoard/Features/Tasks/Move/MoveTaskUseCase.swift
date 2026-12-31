import Foundation

/// What a move did. `receiptID` is the persisted planning receipt; `nil` means
/// every task was already there and nothing was written.
struct MoveResult: Equatable, Sendable {
    let receiptID: UUID?
    let receiptText: String?
    let taskIDs: [UUID]

    static let unchanged = MoveResult(receiptID: nil, receiptText: nil, taskIDs: [])
}

enum HomeTaskReview: String, Codable, Identifiable, Sendable {
    case anytime = "home.anytime"
    case earlier = "home.reviewedSomeday"

    var id: String { rawValue }

    func eligible(
        _ tasks: [PlanningTaskSummary], now: Date, calendar: Calendar = .current
    ) -> [PlanningTaskSummary] {
        switch self {
        case .earlier:
            return WelcomeBackPolicy.olderTasks(in: tasks, now: now, calendar: calendar)
        case .anytime:
            return tasks.filter { task in
                let metadata = task.metadata
                if let start = metadata.startDay?.startDate(calendar: calendar), start > now { return false }
                return task.dependenciesReady && metadata.availability == .actionable
                    && (metadata.unscheduledDisposition == .inbox || metadata.unscheduledDisposition == .someday)
                    && metadata.planningDay == nil && task.scheduledStartAt == nil && task.scheduledEndAt == nil
            }
        }
    }
}

enum HomeTaskReviewError: LocalizedError {
    case changed
    var errorDescription: String? { String(localized: "The plan changed. Review it again.") }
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
    /// Where the time blocks made for a task live. Without it blocks stay put.
    private let blocks: (any InternalTimeBlockRepository)?
    let calendar: Calendar

    init(
        reader: any MovableTaskReading,
        ledger: any PlanningMutationRepository,
        blocks: (any InternalTimeBlockRepository)? = nil,
        calendar: Calendar = .current
    ) {
        self.reader = reader
        self.ledger = ledger
        self.blocks = blocks
        self.calendar = calendar
    }

    func tasks(ids: [UUID]) async throws -> [MovableTask] {
        try await reader.movableTasks(ids: unique(ids))
    }

    /// Finished tasks, and tasks already there, are left alone. Rescue and Eva
    /// pass `settlesInPlace`, so "Today" also brings along the old deadline of a
    /// task that is already planned for today.
    func move(
        taskIDs: [UUID],
        to destination: MoveDestination,
        settlesInPlace: Bool = false,
        now: Date = Date(),
        matching expected: [UUID: MovableTask]? = nil
    ) async throws -> MoveResult {
        let destination = destination.resolved(now: now, calendar: calendar)
        let rule = TaskMoveRule(now: now, calendar: calendar)
        var nextStart: Date?
        if case .laterToday(let start) = destination { nextStart = start }

        var mutations: [PlanMutation] = []
        var moved: [UUID] = []
        for task in try await tasks(ids: taskIDs) where task.isComplete == false {
            // Alert IDs can outlive the tasks they counted. Recheck even the
            // last read, after the user’s earlier choices have been resolved.
            if let expected, expected[task.id] != task { continue }
            var target = destination
            if let start = nextStart {
                target = .laterToday(start: start)
                nextStart = start.addingTimeInterval(task.duration)
            }
            let changes = rule.mutations(moving: task, to: target, settlesInPlace: settlesInPlace)
            guard changes.isEmpty == false else { continue }
            mutations += changes
            moved.append(task.id)
        }
        let text = destination.receiptText(count: moved.count, now: now, calendar: calendar)
        return try await commit(
            mutations, taskIDs: moved, text: text,
            event: destination == .alreadyDone ? .completed : .rescheduled,
            now: now
        )
    }

    /// Use the task as it appeared when the person chose it. The ledger
    /// checks the same revision again inside its write transaction.
    func moveReviewed(
        _ summary: PlanningTaskSummary, to action: HomeTaskReview, now: Date
    ) async throws -> MoveResult {
        guard !action.eligible([summary], now: now, calendar: calendar).isEmpty,
              let task = try await tasks(ids: [summary.id]).first, !task.isComplete,
              task.planning == summary.metadata, task.state.dueDate == summary.dueDate,
              task.state.scheduledStartAt == summary.scheduledStartAt,
              task.state.scheduledEndAt == summary.scheduledEndAt else { throw HomeTaskReviewError.changed }
        let changes: [PlanMutation]
        let text: String
        switch action {
        case .earlier:
            let rule = TaskMoveRule(now: now, calendar: calendar)
            let moves = rule.mutations(moving: task, to: .someday)
            guard !moves.isEmpty else { throw HomeTaskReviewError.changed }
            changes = moves + (try await blocksFollowing(moves, now: now))
            text = String(localized: "Moved to Someday")
        case .anytime:
            // Filing an unscheduled task does not settle its deadline or book a block.
            var updated = task.planning
            updated.planningDay = PlanningDay(date: now, timeZone: calendar.timeZone, calendar: calendar)
            updated.unscheduledDisposition = .inbox
            updated.updatedAt = now
            changes = [.saveTaskMetadata(before: task.planning, after: updated)]
            text = String(localized: "Added to Anytime")
        }
        let receipt = try await ledger.prepare(.batch(changes), source: action.rawValue, summary: text)
        try await ledger.apply(receiptID: receipt.id)
        announce(.rescheduled, taskIDs: [summary.id])
        return .init(receiptID: receipt.id, receiptText: text, taskIDs: [summary.id])
    }

    /// Adding a Someday deadline to a plan changes only its filing. A normal
    /// move also retimes blocks and settles arrived deadlines, which would
    /// silently rewrite the date shown in the briefing.
    func planDeadline(
        taskID: UUID, dueDate: Date, now: Date = Date(), calendar: Calendar = .current
    ) async throws -> MoveResult {
        guard let task = try await tasks(ids: [taskID]).first,
              !task.isComplete, task.rests(as: .someday, calendar: calendar),
              task.state.dueDate == dueDate,
              calendar.startOfDay(for: dueDate) <= calendar.startOfDay(for: now) else { return .unchanged }
        var planned = task.planning
        planned.planningDay = PlanningDay(date: now, timeZone: calendar.timeZone, calendar: calendar)
        planned.unscheduledDisposition = .inbox
        planned.updatedAt = now
        let message = String(localized: "Planned for today")
        let receipt = try await ledger.prepare(
            .saveTaskMetadata(before: task.planning, after: planned), source: Self.receiptSource, summary: message
        )
        guard try await tasks(ids: [taskID]).first == task else { return .unchanged }
        try await ledger.apply(receiptID: receipt.id)
        announce(.rescheduled, taskIDs: [taskID])
        return .init(receiptID: receipt.id, receiptText: message, taskIDs: [taskID])
    }

    /// Match the actual operation recorded by the ledger, including the
    /// post-write revision, before applying its inverse after a relaunch.
    func canUndoDeadline(receiptID: UUID, taskID: UUID) async throws -> Bool {
        let since = Date().addingTimeInterval(-DurableReceipt.defaultLifetime - 60)
        guard let record = try await ledger.fetchMutationReceipts(since: since).first(where: {
            $0.receipt.id == receiptID && $0.state == .applied && $0.receipt.source == Self.receiptSource
        }) else { return false }
        let mutation = try JSONDecoder().decode(PlanMutation.self, from: record.receipt.forwardData)
        guard case let .saveTaskMetadata(before, after) = mutation,
              before.unscheduledDisposition == .someday, after.taskID == taskID,
              let current = try await tasks(ids: [taskID]).first else { return false }
        return !current.isComplete && current.planning == after && current.state.scheduledStartAt == nil
    }

    /// The options below the divider, on the same receipt and Undo.
    func perform(_ action: MoveSecondaryAction, taskIDs: [UUID], now: Date = Date()) async throws -> MoveResult {
        let rule = TaskMoveRule(now: now, calendar: calendar)
        let affected = try await tasks(ids: taskIDs).filter {
            $0.isComplete == false && action.changes($0, now: now, calendar: calendar)
        }
        return try await commit(
            affected.flatMap { rule.mutations(performing: action, on: $0) },
            taskIDs: affected.map(\.id),
            text: action.receiptText(count: affected.count),
            event: action == .delete ? .deleted : .updated,
            now: now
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
        event: HomeTaskMutationEvent,
        now: Date
    ) async throws -> MoveResult {
        guard mutations.isEmpty == false else { return .unchanged }
        let change = PlanMutation.batch(mutations + (try await blocksFollowing(mutations, now: now)))
        let receipt = try await ledger.prepare(change, source: Self.receiptSource, summary: text)
        try await ledger.apply(receiptID: receipt.id)
        announce(event, taskIDs: taskIDs)
        return MoveResult(receiptID: receipt.id, receiptText: text, taskIDs: taskIDs)
    }

    /// The time blocks that change day or time with their task, for the same receipt.
    func blocksFollowing(_ mutations: [PlanMutation], now: Date) async throws -> [PlanMutation] {
        guard let blocks,
              let range = PlanBlocksFollowTasks.searchRange(for: mutations, now: now, calendar: calendar) else { return [] }
        let found = try await blocks.fetchTimeBlocks(from: range.start, to: range.end)
        return PlanBlocksFollowTasks.mutations(following: mutations, blocks: found, now: now, calendar: calendar)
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

    /// Empty when the task is already there, unless `settlesInPlace` finds a
    /// deadline that has arrived and is behind that day. That is not a move, so
    /// the move count stays.
    func mutations(
        moving task: MovableTask,
        to destination: MoveDestination,
        settlesInPlace: Bool = false
    ) -> [PlanMutation] {
        var after = task
        let destination = destination.resolved(now: now, calendar: calendar)
        if settlesInPlace, let day = day(of: destination), task.isPlanned(on: day, calendar: calendar) {
            settleDeadline(&after, on: day)
            return after.state == task.state ? [] : difference(from: task, to: after)
        }
        switch destination {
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

    /// Today or earlier. A deadline still ahead is a fact a move never changes.
    func hasArrived(_ deadline: Date?) -> Bool {
        guard let deadline else { return false }
        return calendar.startOfDay(for: deadline) <= calendar.startOfDay(for: now)
    }

    func mutations(performing action: MoveSecondaryAction, on task: MovableTask) -> [PlanMutation] {
        guard action.changes(task, now: now, calendar: calendar) else { return [] }
        var after = task
        switch action {
        case .keepAsIs: return []
        case .unschedule:
            after.planning.planningDay = nil
            clearTime(&after)
            clearArrivedDeadline(&after)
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
        settleDeadline(&task, on: date)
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
    /// nobody plans from, and a deadline that has arrived would keep it reading
    /// as due. One still ahead stays.
    private func rest(_ task: inout MovableTask, as disposition: UnscheduledDisposition) {
        task.planning.planningDay = nil
        task.planning.unscheduledDisposition = disposition
        task.planning.commitmentLevel = .standard
        task.planning.pinOrder = nil
        clearTime(&task)
        clearArrivedDeadline(&task)
    }

    private func clearArrivedDeadline(_ task: inout MovableTask) {
        guard hasArrived(task.state.dueDate) else { return }
        task.state.dueDate = nil
        task.state.isAllDay = false
    }

    private func clearTime(_ task: inout MovableTask) {
        task.state.scheduledStartAt = nil
        task.state.scheduledEndAt = nil
    }

    /// The deadline keeps its time of day, unless that has gone by.
    private func settleDeadline(_ task: inout MovableTask, on date: Date) {
        guard let due = task.state.dueDate else { return }
        let moved = time(of: due, on: date)
        settleDeadline(&task, movingTo: moved >= now ? moved : calendar.startOfDay(for: date))
    }

    private func day(of destination: MoveDestination) -> Date? {
        switch destination {
        case .today: now
        case .tomorrow: calendar.date(byAdding: .day, value: 1, to: now)
        case .day(let date): date
        case .laterToday, .someday, .letGo, .alreadyDone: nil
        }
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
