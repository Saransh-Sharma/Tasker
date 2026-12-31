import Foundation

extension UndoReceipts {
    /// One for every Track screen, so a receipt outlives the screen it began on.
    static let track = UndoReceipts()
}

extension TrackFoundationStore {
    private var goalRecorder: GoalProgressRecorder {
        GoalProgressRecorder(goals: repository, entries: phaseIIRepository)
    }

    func goalProgress(_ goal: GoalDefinition) -> GoalProgressSnapshot? {
        snapshot.goals.first { $0.goalID == goal.id }
    }

    @discardableResult
    func addOne(to goal: GoalDefinition) async -> Bool {
        let next = GoalManualProgress.next(for: goal, from: goalProgress(goal))
        return await record(next, for: goal, message: String(localized: "1 added to \(goal.title)"))
    }

    /// `value` is what the goal should read now, in its stored unit.
    @discardableResult
    func setProgress(_ value: Double, for goal: GoalDefinition) async -> Bool {
        let shown = GoalFact.value(value, of: goal)
        return await record(value, for: goal, message: String(localized: "\(goal.title) set to \(shown)"))
    }

    private func record(_ value: Double, for goal: GoalDefinition, message: String) async -> Bool {
        let change = GoalManualProgress.change(to: value, from: goalProgress(goal))
        guard let entryID = try? await goalRecorder.record(change, for: goal) else {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t save progress. Try again.")
            return false
        }
        await load()
        Haptic.commit.play()
        SystemSurfaceRefresher.requestRefreshSoon()
        UndoReceipts.track.offer(message) { [self] in await removeProgress(entryID) }
        return true
    }

    private func removeProgress(_ entryID: UUID) async -> Bool {
        do { try await goalRecorder.remove(entryID: entryID) } catch {
            errorMessage = String(localized: "Couldn’t undo. Try again.")
            return false
        }
        await load()
        SystemSurfaceRefresher.requestRefreshSoon()
        return true
    }

    func setTargetDate(_ date: Date, for goal: GoalDefinition) async {
        var draft = GoalDraft(goal: goal)
        draft.targetDate = date
        await saveGoal(existing: goal, draft: draft)
    }
}
