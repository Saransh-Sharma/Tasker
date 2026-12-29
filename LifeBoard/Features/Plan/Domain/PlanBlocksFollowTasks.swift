import Foundation

/// The time blocks that go along when a task changes day.
///
/// A block made for a task is that task's time. Moving the task to tomorrow
/// used to leave the block on today's canvas, holding time for work that was no
/// longer planned there.
enum PlanBlocksFollowTasks {
    private struct Move {
        let from: Date?
        let to: Date?
    }

    /// The span to look for blocks in; `nil` when no task changes day.
    static func searchRange(for mutations: [PlanMutation], now: Date, calendar: Calendar) -> DateInterval? {
        let moves = moves(in: mutations, calendar: calendar)
        guard moves.isEmpty == false else { return nil }
        let today = calendar.startOfDay(for: now)
        let days = moves.values.compactMap(\.from) + [today]
        guard let first = days.min(), let last = days.max(),
              let end = calendar.date(byAdding: .month, value: 1, to: last) else { return nil }
        return DateInterval(start: first, end: end)
    }

    /// Each block keeps its clock time on the new day. It is removed instead
    /// when the task leaves every day, or when that time has gone by.
    static func mutations(
        following mutations: [PlanMutation],
        blocks: [InternalTimeBlock],
        now: Date,
        calendar: Calendar
    ) -> [PlanMutation] {
        let moves = moves(in: mutations, calendar: calendar)
        let handled = blockIDs(in: mutations)
        let today = calendar.startOfDay(for: now)
        return blocks.compactMap { block in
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
            var moved = block
            moved.startAt = start
            moved.endAt = start.addingTimeInterval(block.duration)
            moved.updatedAt = now
            return .saveTimeBlock(before: block, after: moved)
        }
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
