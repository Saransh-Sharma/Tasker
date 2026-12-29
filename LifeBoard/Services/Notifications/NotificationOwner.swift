import Foundation

/// The feature a pending notification belongs to.
enum NotificationOwner: String, Codable, CaseIterable, Hashable, Sendable {
    case tasks
    case habits
    case medication
    case trackers
    case fasting
    case focus
    case rituals
    case weekly
    case routines
    case other

    private static let snoozePrefix = "task.snooze."

    /// Every identifier prefix the app schedules with. Weekly
    /// schedules nothing today, so it has none.
    private static let owners: [(prefix: String, owner: NotificationOwner)] = [
        ("task.reminder.", .tasks),
        ("task.dueSoon.", .tasks),
        ("task.overdue.", .tasks),
        ("daily.morning.", .rituals),
        ("daily.nightly.", .rituals),
        ("daily.reflection.", .rituals),
        ("lifeboard.habit.", .habits),
        ("lifeboard.medication.", .medication),
        ("lifeboard.tracker.", .trackers),
        ("lifeboard.routine.", .routines),
        ("lifeboard.focus.fallback.", .focus),
        ("fasting.reminder.", .fasting)
    ]

    init(identifier: String) {
        // A snooze carries the identifier it came from, so a snoozed morning
        // plan still belongs to the rituals.
        if identifier.hasPrefix(Self.snoozePrefix) {
            let original = NotificationOwner(identifier: String(identifier.dropFirst(Self.snoozePrefix.count)))
            self = original == .other ? .tasks : original
            return
        }
        self = Self.owners.first { identifier.hasPrefix($0.prefix) }?.owner ?? .other
    }
}
