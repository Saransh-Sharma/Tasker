import Foundation
import LifeBoardUI

/// An ended session as a past block on a day's timeline. Read from the
/// sessions each time; nothing is stored for it.
struct FocusTimelineBlock: Equatable, Identifiable, Sendable {
    /// The session's id.
    let id: UUID
    let taskID: UUID?
    /// The planned block it was started from, which it may overlap.
    let timeBlockID: UUID?
    let title: String
    let startAt: Date
    /// The start plus the time focused. The stored end can be hours later,
    /// when a spent session waited, paused, for its "Finish".
    let endAt: Date

    /// "30 min"
    var lengthText: String { LifeBoardDuration.text(seconds: endAt.timeIntervalSince(startAt)) }

    /// The day's ended sessions of a minute or more, earliest first.
    static func blocks(
        from sessions: [FocusSessionV2],
        on day: PlanningDay,
        calendar: Calendar = .current,
        title: (FocusSessionV2) -> String?
    ) -> [FocusTimelineBlock] {
        guard let dayStart = day.startDate(calendar: calendar),
              let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        var seen: Set<UUID> = []
        return sessions.compactMap { session -> FocusTimelineBlock? in
            guard session.state == .ended, let endedAt = session.endedAt else { return nil }
            let focused = session.focusedDuration(at: endedAt)
            let endAt = session.startedAt.addingTimeInterval(focused)
            guard focused >= 60, session.startedAt < dayEnd, endAt > dayStart,
                  seen.insert(session.id).inserted else { return nil }
            return FocusTimelineBlock(
                id: session.id,
                taskID: session.taskID,
                timeBlockID: session.timeBlockID,
                title: title(session) ?? String(localized: "Focus"),
                startAt: session.startedAt,
                endAt: endAt
            )
        }
        .sorted { ($0.startAt, $0.id.uuidString) < ($1.startAt, $1.id.uuidString) }
    }
}
