import Foundation

/// Progress a person enters on the goal itself, without linking anything.
///
/// Each entry is stored like a tracker value whose tracker is the goal, and one
/// link points the goal at its own entries. Progress, history and sync then
/// work exactly as they do for a linked tracker.
public enum GoalManualProgress {
    /// Marks an entry as a goal's, so no list, export or evidence of tracker
    /// logs takes it for one. Never shown.
    private static let entryMark = "goal-progress"

    static func entry(_ change: Double, for goalID: UUID, at date: Date) -> TrackerEntryValue {
        TrackerEntryValue(trackerID: goalID, timestamp: date, numericValue: change, note: entryMark)
    }

    static func isGoalEntry(_ entry: TrackerEntryValue) -> Bool { entry.note == entryMark }

    public static func isManual(_ link: GoalLink) -> Bool {
        link.source == .trackerMeasure && link.sourceID == link.goalID
    }

    /// The links that count for a goal. Its own link counts once, and only
    /// while it has entries: undoing the only one leaves nothing recorded.
    static func counted(
        _ links: [GoalLink],
        for goal: GoalDefinition,
        samples: [GoalProgressSample]
    ) -> [GoalLink] {
        let own = links.filter { $0.goalID == goal.id }
        let manual = own.first { link in isManual(link) && samples.contains { $0.linkID == link.id } }
        return own.filter { isManual($0) == false } + (manual.map { [$0] } ?? [])
    }

    /// What to add so the goal reads `value`.
    static func change(to value: Double, from progress: GoalProgressSnapshot?) -> Double {
        value - (progress?.currentValue ?? 0)
    }

    /// The value after "+1". A goal with a starting value counts on from it.
    static func next(for goal: GoalDefinition, from progress: GoalProgressSnapshot?) -> Double {
        (progress?.currentValue ?? goal.baselineValue ?? 0) + 1
    }
}

struct GoalProgressRecorder: Sendable {
    let goals: any TrackFoundationRepository
    let entries: any PhaseIIRepository

    /// Returns the entry, so Undo can remove it.
    func record(_ change: Double, for goal: GoalDefinition, at date: Date = Date()) async throws -> UUID {
        // The link first: without entries it counts for nothing.
        let links = try await goals.fetchGoalLinks(goalID: goal.id)
        if links.contains(where: GoalManualProgress.isManual) == false {
            try await goals.saveGoalLink(.init(goalID: goal.id, source: .trackerMeasure, sourceID: goal.id, createdAt: date))
        }
        let entry = GoalManualProgress.entry(change, for: goal.id, at: date)
        try await entries.saveTrackerEntry(entry)
        return entry.id
    }

    func remove(entryID: UUID) async throws {
        try await entries.deleteTrackerEntry(id: entryID)
    }
}
