import Foundation
import LifeBoardDomain
import UserNotifications

/// The same notification, shown again later. It needs none of the app's data,
/// so it works on a cold launch and a locked phone.
enum LaterReminder {
    private static let prefix = "task.snooze."
    private static let aboutKey = "lifeboard.reply.about"

    /// One per reminder: putting it off twice moves it, and never adds another.
    static func identifier(for identifier: String) -> String { prefix + original(identifier) }

    static func original(_ identifier: String) -> String {
        var identifier = identifier
        while identifier.hasPrefix(prefix) { identifier.removeFirst(prefix.count) }
        return identifier
    }

    static func about(_ info: [AnyHashable: Any]) -> Date? {
        (info[aboutKey] as? String).flatMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:))
    }

    static func request(
        repeating request: UNNotificationRequest,
        deliveredAt: Date,
        after interval: TimeInterval
    ) -> UNNotificationRequest {
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        // The day it was first about, so "Done" after midnight logs that day.
        content.userInfo[aboutKey] = String((about(request.content.userInfo) ?? deliveredAt).timeIntervalSince1970)
        // The old fire date, which the gate would believe.
        content.userInfo[LocalNotificationRequest.UserInfoKey.fireDateUnix] = nil
        return UNNotificationRequest(
            identifier: identifier(for: request.identifier),
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, interval), repeats: false)
        )
    }

    /// Whether a reconcile should leave this one pending. It used to clear all
    /// of them, so "In 1 hour" was lost whenever the app was opened first.
    static func isStillWanted(_ identifier: String, taskID: UUID?, tasks: [TaskDefinition], closedStamps: Set<String>) -> Bool {
        guard identifier.hasPrefix(prefix) else { return false }
        let original = original(identifier)
        switch NotificationOwner(identifier: original) {
        case .tasks:
            guard let taskID else { return original.hasPrefix("task.overdue.digest.") }
            return tasks.contains { $0.id == taskID && $0.isComplete == false }
        case .rituals:
            return closedStamps.contains { original.hasPrefix("daily.nightly.\($0)") } == false
        default:
            return true
        }
    }

    /// "Later" reminders for habits that have an answer today.
    static func answeredHabitIDs(
        in rows: [HabitLibraryRow],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [String] {
        rows.filter { row in
            row.last14Days.contains {
                calendar.isDate($0.date, inSameDayAs: now) && $0.state != .none && $0.state != .future
            }
        }
        .flatMap { HabitReminderPolicy.identifiers(for: $0.habitID).map(identifier(for:)) }
    }
}
