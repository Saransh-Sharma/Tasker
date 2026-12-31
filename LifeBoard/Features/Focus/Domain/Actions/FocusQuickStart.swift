import Foundation
import LifeBoardDomain

/// Starts a focus session on a task with no setup. The one implementation
/// behind every "Start focus": Home, Plan and task detail.
struct FocusQuickStart: Sendable {
    enum Outcome: Equatable, Sendable {
        case started(UUID)
        /// Another session was running, so it is opened instead of replaced.
        case alreadyRunning(UUID)
        case failed

        /// The session to open, if there is one.
        var sessionID: UUID? {
            switch self {
            case .started(let id), .alreadyRunning(let id): id
            case .failed: nil
            }
        }
    }

    static let defaultDuration: TimeInterval = 25 * 60

    private let commands: FocusSessionCommands

    init(commands: FocusSessionCommands) {
        self.commands = commands
    }

    /// The estimate, or 25 minutes when there is none.
    static func duration(for estimate: TimeInterval?) -> TimeInterval {
        guard let estimate, estimate > 0 else { return defaultDuration }
        return estimate
    }

    /// `origin` is the root the person started from, and returns to.
    func start(
        taskID: UUID,
        estimate: TimeInterval?,
        timeBlockID: UUID? = nil,
        origin: Destination = .plan
    ) async -> Outcome {
        await start(.init(
            taskID: taskID,
            timeBlockID: timeBlockID,
            mode: .countdown(duration: Self.duration(for: estimate))
        ), origin: origin)
    }

    /// For the options sheet, which chooses the mode and goal itself.
    func start(_ request: FocusSessionStartRequest, origin: Destination = .plan) async -> Outcome {
        do {
            let recovery = try await commands.start(request)
            FocusOrigin.remember(origin, for: recovery.session.id)
            // The same action taken by voice donates itself.
            IntentDonations.focusSessionStarted()
            return .started(recovery.session.id)
        } catch FocusSessionCommandError.alreadyActive(let runningID) {
            return .alreadyRunning(runningID)
        } catch {
            logError(event: "focus_quick_start_failed", message: "Could not start a focus session", fields: ["error": String(describing: error)])
            return .failed
        }
    }
}
