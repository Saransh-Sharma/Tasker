import Foundation
import LifeBoardDomain
import UserNotifications

/// The same notification, shown again later. It needs none of the app's data,
/// so it works on a cold launch and a locked phone.
enum LaterReminder {
    private static let prefix = "task.snooze."
    private static let aboutKey = "lifeboard.reply.about"
    static let dueKey = "lifeboard.dueUnix"

    /// One per reminder: putting it off twice moves it, and never adds another.
    static func identifier(for identifier: String) -> String { prefix + original(identifier) }

    static func original(_ identifier: String) -> String {
        var identifier = identifier
        while identifier.hasPrefix(prefix) { identifier.removeFirst(prefix.count) }
        return identifier
    }

    static func about(_ info: [AnyHashable: Any]) -> Date? {
        timestamp(info[aboutKey])
    }

    private static func timestamp(_ raw: Any?) -> Date? {
        guard let value = raw as? String, let seconds = TimeInterval(value), seconds.isFinite else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    /// "Due in 15 min" is already wrong by the next delivery. Older reminders
    /// lack a deadline, so keep their task title and leave the interval out.
    static func body(for request: UNNotificationRequest) -> String {
        let info = request.content.userInfo
        let kind = info[LocalNotificationRequest.UserInfoKey.kind] as? String
        let identifier = original(request.identifier)
        let isDueSoon = kind == LocalNotificationKind.dueSoon.rawValue || identifier.hasPrefix("task.dueSoon.")
        let isReminder = kind == LocalNotificationKind.taskReminder.rawValue || identifier.hasPrefix("task.reminder.")
        guard isDueSoon || isReminder else { return request.content.body }
        guard let due = timestamp(info[dueKey]) else { return isDueSoon ? "" : request.content.body }
        let allDay = isReminder && Calendar.current.startOfDay(for: due) == due
        let deadline = due.formatted(date: .abbreviated, time: allDay ? .omitted : .shortened)
        return String(localized: "Due \(deadline)")
    }

    /// A second snooze changes delivery time, never the deadline or the
    /// original evening that the Move action refers to.
    static func carriedInfo(from info: [AnyHashable: Any], now: Date) -> [String: String] {
        var carried = EveningReminder.carriedInfo(from: info)
        if let due = timestamp(info[dueKey]) { carried[dueKey] = String(due.timeIntervalSince1970) }
        if !EveningReminder.taskIDs(in: info).isEmpty {
            let evening = about(info) ?? timestamp(info[LocalNotificationRequest.UserInfoKey.fireDateUnix]) ?? now
            carried[aboutKey] = String(evening.timeIntervalSince1970)
        }
        return carried
    }

    static func request(
        repeating request: UNNotificationRequest,
        deliveredAt: Date,
        after interval: TimeInterval
    ) -> UNNotificationRequest {
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        content.body = body(for: request)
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
