import Foundation

/// A Pomodoro phase ends at a stored date. A pause stops the clock at the
/// moment it began, and a resume moves the date by the length of the pause.
extension FocusPomodoroPhase {
    func moved(by interval: TimeInterval) -> FocusPomodoroPhase {
        FocusPomodoroPhase(
            kind: kind,
            round: round,
            phaseStartedAt: phaseStartedAt.addingTimeInterval(interval),
            phaseEndsAt: phaseEndsAt.addingTimeInterval(interval)
        )
    }

    func remaining(in session: FocusSessionV2, at date: Date) -> TimeInterval {
        max(0, phaseEndsAt.timeIntervalSince(session.pausedAt ?? date))
    }
}

extension FocusSessionCompanionStore {
    /// The companion after a resume. Only a real change from paused to running
    /// moves the phase, so a replayed command moves nothing.
    func resumePhase(
        from before: FocusSessionV2?,
        to after: FocusSessionV2,
        at date: Date
    ) throws -> FocusSessionCompanion? {
        let known = try companion(sessionID: after.id, now: date)
        guard before?.state == .paused, after.state == .running,
              let pausedAt = before?.pausedAt,
              let phase = known?.pomodoroPhase else { return known }
        let pause = max(0, date.timeIntervalSince(pausedAt))
        return try updatePomodoroPhase(sessionID: after.id, phase: phase.moved(by: pause), at: date)
    }
}

extension FocusSessionV2 {
    /// This session as its receipt recorded it. The surface's own copy was
    /// read at the start, so it knows nothing of later pauses or extensions.
    func settled(with receipt: FocusExecutionReceipt) -> FocusSessionV2 {
        var settled = self
        settled.state = .ended
        settled.pausedAt = nil
        settled.targetDuration = receipt.targetDuration
        settled.startedAt = receipt.startedAt
        settled.endedAt = receipt.endedAt
        settled.accumulatedPauseDuration = max(
            0,
            receipt.endedAt.timeIntervalSince(receipt.startedAt) - receipt.actualFocusedDuration
        )
        settled.outcome = receipt.outcome
        return settled
    }
}
