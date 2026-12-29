import Foundation

/// Habit widget taps waiting for the app, oldest first.
///
/// One file held one command, so a second tap replaced the first and a tap
/// older than 15 minutes was thrown away. Every tap is kept here until the app
/// has applied it.
public enum HabitAmountActionQueue {
    @discardableResult
    public static func append(_ command: HabitAmountActionCommand) -> Bool {
        guard let url = AppGroupConstants.habitAmountActionQueueURL else { return false }
        return append(command, at: url)
    }

    @discardableResult
    public static func append(_ command: HabitAmountActionCommand, at url: URL) -> Bool {
        mutate(at: url) { queue in
            guard queue.contains(where: { $0.commandID == command.commandID }) == false else { return }
            queue.append(command)
        }
    }

    /// Everything waiting, including a tap an older widget left in the
    /// single-command file.
    public static func read() -> [HabitAmountActionCommand] {
        guard let url = AppGroupConstants.habitAmountActionQueueURL else { return [] }
        if let legacyURL = AppGroupConstants.habitAmountActionCommandURL,
           let data = try? Data(contentsOf: legacyURL),
           let legacy = try? JSONDecoder().decode(HabitAmountActionCommand.self, from: data),
           append(.init(
               commandID: legacy.commandID, habitID: legacy.habitID, kind: legacy.kind,
               delta: legacy.delta, createdAt: legacy.createdAt
           ), at: url) {
            try? FileManager.default.removeItem(at: legacyURL)
        }
        return read(from: url)
    }

    public static func read(from url: URL) -> [HabitAmountActionCommand] {
        var queue: [HabitAmountActionCommand] = []
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &error) {
            queue = decode($0)
        }
        return queue
    }

    @discardableResult
    public static func remove(ids: Set<UUID>) -> Bool {
        guard let url = AppGroupConstants.habitAmountActionQueueURL else { return false }
        return remove(ids: ids, at: url)
    }

    @discardableResult
    public static func remove(ids: Set<UUID>, at url: URL) -> Bool {
        mutate(at: url) { $0.removeAll { ids.contains($0.commandID) } }
    }

    /// One read-change-write across the app and its extensions. An atomic
    /// write alone still lets two processes read the same old queue.
    private static func mutate(at url: URL, _ change: (inout [HabitAmountActionCommand]) -> Void) -> Bool {
        var error: NSError?
        var didWrite = false
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &error) { url in
            var queue = decode(url)
            change(&queue)
            guard let data = try? JSONEncoder().encode(queue) else { return }
            didWrite = (try? data.write(to: url, options: .atomic)) != nil
        }
        return error == nil && didWrite
    }

    private static func decode(_ url: URL) -> [HabitAmountActionCommand] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([HabitAmountActionCommand].self, from: data)) ?? []
    }
}

public extension TaskListWidgetHabitSnapshot {
    /// Today's habits as they will read once waiting taps are applied, so a
    /// tap shows at once instead of inviting a second one.
    func applying(_ commands: [HabitAmountActionCommand], calendar: Calendar = .current) -> TaskListWidgetHabitSnapshot {
        let today = commands.filter { $0.createdAt > updatedAt && calendar.isDate($0.createdAt, inSameDayAs: date) }
        guard today.isEmpty == false else { return self }
        var next = self
        next.primaryHabit = primaryHabit?.applying(today)
        next.today = self.today?.map { $0.applying(today) }
        // "2 of 5" moves with the rings.
        for (before, after) in zip(self.today ?? [], next.today ?? []) {
            let change = (after.todayState == .completedToday ? 1 : 0) - (before.todayState == .completedToday ? 1 : 0)
            next.completedTodayCount = max(0, next.completedTodayCount + change)
            next.dueCount = max(0, next.dueCount - change)
        }
        return next
    }
}

private extension TaskListWidgetHabitPrimary {
    func applying(_ commands: [HabitAmountActionCommand]) -> TaskListWidgetHabitPrimary {
        let mine = commands.filter { $0.habitID == habitID }
        guard mine.isEmpty == false else { return self }
        var next = self
        for command in mine {
            switch command.kind {
            case .step:
                let before = next.currentAmount ?? 0
                let after = max(0, before + command.delta)
                next.currentAmount = after
                guard let target = next.targetValue, target > 0 else { continue }
                if after >= target {
                    next.todayState = .completedToday
                } else if before >= target {
                    next.todayState = .due
                }
            case .complete, .abstain:
                next.todayState = .completedToday
            case .reset:
                next.todayState = .due
            }
        }
        if let last = next.week.indices.last, next.week[last].mark != nil {
            next.week[last].mark = next.todayMark
        }
        return next
    }
}

public extension TaskListWidgetSnapshot {
    /// The stored snapshot plus taps still waiting for the app. Every widget
    /// with a habit button loads this, or a tap would seem to do nothing and
    /// be made twice.
    static func loadWithWaitingTaps() -> TaskListWidgetSnapshot {
        var snapshot = load()
        snapshot.habit = snapshot.habit.applying(HabitAmountActionQueue.read())
        return snapshot
    }
}
