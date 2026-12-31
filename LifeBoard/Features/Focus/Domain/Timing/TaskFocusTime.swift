import Foundation
import LifeBoardUI

/// The focused time of a task: always the sum of its ended sessions, never a
/// running tally, so counting the same session twice is not possible.
enum TaskFocusTime {
    static func total(for taskID: UUID, in sessions: [FocusSessionV2]) -> TimeInterval {
        var counted: Set<UUID> = []
        return sessions.reduce(0) { total, session in
            guard session.taskID == taskID,
                  session.state == .ended,
                  let endedAt = session.endedAt,
                  counted.insert(session.id).inserted else { return total }
            return total + session.focusedDuration(at: endedAt)
        }
    }

    /// "25 min planned · 40 min focused". Either fact stands alone; nil when
    /// there is neither. `focused` is the task's `actualDuration`.
    static func facts(planned: TimeInterval?, focused: TimeInterval?) -> String? {
        var facts: [String] = []
        if let planned = minutesText(planned) { facts.append(String(localized: "\(planned) planned")) }
        if let focused = minutesText(focused) { facts.append(String(localized: "\(focused) focused")) }
        return facts.isEmpty ? nil : facts.joined(separator: " · ")
    }

    /// Nil under half a minute, which would read as "0 min".
    private static func minutesText(_ duration: TimeInterval?) -> String? {
        guard let duration, duration >= 30 else { return nil }
        return LifeBoardDuration.text(seconds: duration)
    }
}
