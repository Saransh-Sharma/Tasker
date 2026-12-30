import Foundation

/// The time blocks that go along when a task changes day or time.
///
/// A block made for a task is that task's time. Moving the task to tomorrow
/// used to leave the block on today's canvas, holding time for work that was no
/// longer planned there.
enum PlanBlocksFollowTasks {
    private struct Move {
        let from: Date?
        let to: Date?
    }

    /// A new time for a task, on the same day or another.
    private struct Retime {
        /// The day its block is on now; `nil` for a task planned on no day.
        let day: Date?
        let from: Date?
        let to: Date
    }

    /// The span to look for blocks in; `nil` when no task changes day or time.
    static func searchRange(for mutations: [PlanMutation], now: Date, calendar: Calendar) -> DateInterval? {
        let moves = moves(in: mutations, calendar: calendar)
        let retimes = retimes(in: mutations, calendar: calendar)
        guard moves.isEmpty == false || retimes.isEmpty == false else { return nil }
        let today = calendar.startOfDay(for: now)
        let days = moves.values.compactMap(\.from) + retimes.values.compactMap(\.day) + [today]
        guard let first = days.min(), let last = days.max(),
              let end = calendar.date(byAdding: .month, value: 1, to: last) else { return nil }
        return DateInterval(start: first, end: end)
    }

    /// Each block keeps its clock time on the new day. It is removed instead
    /// when the task leaves every day, or when that time has gone by. A task
    /// given a new time takes its own block there, at the same length.
    static func mutations(
        following mutations: [PlanMutation],
        blocks: [InternalTimeBlock],
        now: Date,
        calendar: Calendar
    ) -> [PlanMutation] {
        let moves = moves(in: mutations, calendar: calendar)
        let handled = blockIDs(in: mutations)
        let today = calendar.startOfDay(for: now)
        let retimed = retimedBlocks(
            retimes(in: mutations, calendar: calendar),
            blocks: blocks.filter { handled.contains($0.id) == false }, today: today, calendar: calendar
        )
        return blocks.compactMap { block in
            if let start = retimed[block.id] {
                return start == block.startAt ? nil : .saveTimeBlock(before: block, after: moved(block, to: start, now: now))
            }
            guard let taskID = block.taskID, let move = moves[taskID], handled.contains(block.id) == false else { return nil }
            // A task planned on no day can still have been placed on the canvas.
            let belongs = move.from.map { calendar.isDate(block.startAt, inSameDayAs: $0) } ?? (block.startAt >= today)
            guard belongs else { return nil }
            guard let day = move.to else { return .deleteTimeBlock(block) }
            let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: block.startAt), to: day).day ?? 0
            guard offset != 0 else { return nil }
            guard let start = calendar.date(byAdding: .day, value: offset, to: block.startAt), start >= now else {
                return .deleteTimeBlock(block)
            }
            return .saveTimeBlock(before: block, after: moved(block, to: start, now: now))
        }
    }

    private static func moved(_ block: InternalTimeBlock, to start: Date, now: Date) -> InternalTimeBlock {
        var moved = block
        moved.startAt = start
        moved.endAt = start.addingTimeInterval(block.duration)
        moved.updatedAt = now
        return moved
    }

    /// Where each retimed task's own block goes: the one that starts when the
    /// task did, else its only one that day. The other parts of a split task
    /// have times of their own, and a fixed block keeps its time.
    private static func retimedBlocks(
        _ retimes: [UUID: Retime],
        blocks: [InternalTimeBlock],
        today: Date,
        calendar: Calendar
    ) -> [UUID: Date] {
        var result: [UUID: Date] = [:]
        for (taskID, retime) in retimes {
            let candidates = blocks.filter { block in
                guard block.taskID == taskID else { return false }
                return retime.day.map { calendar.isDate(block.startAt, inSameDayAs: $0) } ?? (block.startAt >= today)
            }
            let own = candidates.first { $0.startAt == retime.from } ?? (candidates.count == 1 ? candidates.first : nil)
            if let own, own.isFixed == false { result[own.id] = retime.to }
        }
        return result
    }

    /// Tasks whose time of day changes. A move to another day at the same time
    /// is not one: there every block keeps its own time.
    private static func retimes(in mutations: [PlanMutation], calendar: Calendar) -> [UUID: Retime] {
        let changes = flattened(mutations)
        var plannedDays: [UUID: Date] = [:]
        for case let .saveTaskMetadata(before, _) in changes {
            plannedDays[before.taskID] = before.planningDay?.startDate(calendar: calendar)
        }
        var result: [UUID: Retime] = [:]
        for case let .setTaskMoveState(taskID, before, after) in changes {
            guard after.isAllDay == false, let to = after.scheduledStartAt else { continue }
            if let from = before.scheduledStartAt, clock(from, calendar: calendar) == clock(to, calendar: calendar) { continue }
            result[taskID] = Retime(
                day: plannedDays[taskID] ?? before.scheduledStartAt, from: before.scheduledStartAt, to: to
            )
        }
        return result
    }

    private static func clock(_ date: Date, calendar: Calendar) -> DateComponents {
        calendar.dateComponents([.hour, .minute], from: date)
    }

    private static func moves(in mutations: [PlanMutation], calendar: Calendar) -> [UUID: Move] {
        var result: [UUID: Move] = [:]
        for mutation in flattened(mutations) {
            guard case let .saveTaskMetadata(before, after) = mutation,
                  before.planningDay != after.planningDay else { continue }
            result[after.taskID] = Move(
                from: before.planningDay?.startDate(calendar: calendar),
                to: after.planningDay?.startDate(calendar: calendar)
            )
        }
        return result
    }

    /// Blocks the change already moves or removes itself.
    private static func blockIDs(in mutations: [PlanMutation]) -> Set<UUID> {
        Set(flattened(mutations).compactMap { mutation in
            switch mutation {
            case let .saveTimeBlock(_, after): after.id
            case let .deleteTimeBlock(block): block.id
            default: nil
            }
        })
    }

    private static func flattened(_ mutations: [PlanMutation]) -> [PlanMutation] {
        mutations.flatMap { mutation -> [PlanMutation] in
            if case let .batch(values) = mutation { return flattened(values) }
            return [mutation]
        }
    }
}
