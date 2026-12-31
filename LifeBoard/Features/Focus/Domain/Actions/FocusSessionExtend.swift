import Foundation

/// Why a session was paused, when nobody chose to pause it.
public enum FocusPauseReason: String, Codable, Hashable, Sendable {
    /// The last planned moment was reached, which is not an interruption.
    case plannedEnd

    /// A Pomodoro stops after its last phase, long past its one-phase target,
    /// so only its companion can tell that stop from an interruption. The
    /// companion's file drops fractions of a second, so its end can read up to
    /// a second early; any stop from then on is past the plan.
    static func automatic(at date: Date, companion: FocusSessionCompanion?) -> FocusPauseReason? {
        guard let lastPhaseEnd = FocusPomodoroNotificationPlan.lastPhaseEnd(for: companion),
              date.addingTimeInterval(0.5) >= lastPhaseEnd else { return nil }
        return .plannedEnd
    }
}

extension FocusSessionV2 {
    /// What one tap of "+5 min" adds.
    static let extensionTime: TimeInterval = 5 * 60

    /// Only a running, timed session with time left. A spent one offers
    /// "+10 min" instead, and a Pomodoro's target is a single phase.
    func canExtend(companion: FocusSessionCompanion? = nil, at date: Date = Date()) -> Bool {
        guard state == .running, targetDuration > 0, focusedDuration(at: date) < targetDuration else { return false }
        if case .pomodoro = companion?.mode { return false }
        return true
    }

    mutating func addExtensionIfRunning(at date: Date) {
        if canExtend(at: date) { targetDuration += Self.extensionTime }
    }

    /// "+5 min"
    static var extensionTitle: String {
        String(localized: "+\(Int(extensionTime / 60)) min")
    }
}

extension FocusSessionCommands {
    /// Moves the planned end five minutes later, with its alert and Live
    /// Activity. Repeating a command ID adds nothing.
    @discardableResult
    func extend(
        sessionID: UUID,
        at date: Date = Date(),
        commandID: UUID = UUID()
    ) async throws -> FocusSessionRecovery {
        guard let current = try await repository.session(id: sessionID) else {
            throw FocusSessionCommandError.sessionNotFound(sessionID)
        }
        let companion = try await companionStore.companion(sessionID: sessionID, now: date)
        guard current.canExtend(companion: companion, at: date) else {
            return .init(session: current, companion: companion)
        }
        let session = try await repository.handle(.init(
            id: commandID,
            sessionID: sessionID,
            kind: .extend,
            occurredAt: date
        ))
        await synchronizePresentation(session)
        return .init(session: session, companion: companion)
    }
}
