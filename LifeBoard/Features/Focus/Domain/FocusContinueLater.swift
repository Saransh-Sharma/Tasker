import Foundation

/// The task a focus session was put down on with "Continue later".
///
/// The choice was saved with the session and never shown again, so nothing
/// was there to continue from. Home offers it until it is picked up, finished
/// or replaced by a newer one.
enum FocusContinueLater {
    private static let key = "lifeboard.focus.continueLaterTaskID.v1"

    static func sessionEnded(taskID: UUID?, outcome: FocusCompletionOutcome, defaults: UserDefaults = .standard) {
        guard let taskID else { return }
        if outcome == .continueLater {
            defaults.set(taskID.uuidString, forKey: key)
        } else {
            clear(taskID, defaults: defaults)
        }
    }

    static func sessionStarted(taskID: UUID?, defaults: UserDefaults = .standard) {
        if let taskID { clear(taskID, defaults: defaults) }
    }

    /// The saved task, if it is still open.
    static func task(in open: [PlanningTaskSummary], defaults: UserDefaults = .standard) -> PlanningTaskSummary? {
        guard let id = defaults.string(forKey: key).flatMap(UUID.init(uuidString:)) else { return nil }
        return open.first { $0.id == id && $0.metadata.unscheduledDisposition == .inbox }
    }

    private static func clear(_ taskID: UUID, defaults: UserDefaults) {
        if defaults.string(forKey: key) == taskID.uuidString { defaults.removeObject(forKey: key) }
    }
}
