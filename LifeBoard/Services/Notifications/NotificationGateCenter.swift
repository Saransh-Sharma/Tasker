import Foundation
import UserNotifications

/// A request on its way through the gate. `UNNotificationRequest` is immutable
/// once created but is not marked `Sendable`.
struct GatedNotification: @unchecked Sendable {
    static let ownerKey = "lifeboard.notification_owner"

    let request: UNNotificationRequest

    init(_ request: UNNotificationRequest) {
        self.request = request
    }

    init(identifier: String, content: UNNotificationContent, trigger: UNNotificationTrigger?) {
        self.init(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }

    /// Records the owner, and the fire date of a one-time request: the system
    /// reports a pending interval trigger as if it had just been scheduled.
    func stamped(owner: NotificationOwner, now: Date) -> GatedNotification {
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else { return self }
        content.userInfo[Self.ownerKey] = owner.rawValue
        let dateKey = LocalNotificationRequest.UserInfoKey.fireDateUnix
        if request.trigger?.repeats != true,
           content.userInfo[dateKey] == nil,
           let date = Self.nextDate(of: request.trigger, now: now) {
            content.userInfo[dateKey] = String(Int(date.timeIntervalSince1970.rounded()))
        }
        return GatedNotification(identifier: request.identifier, content: content, trigger: request.trigger)
    }

    func budgetRequest(now: Date) -> NotificationBudgetRequest {
        let info = request.content.userInfo
        let repeats = request.trigger?.repeats ?? false
        let stampedDate = (info[LocalNotificationRequest.UserInfoKey.fireDateUnix] as? String)
            .flatMap(TimeInterval.init)
            .map(Date.init(timeIntervalSince1970:))
        return NotificationBudgetRequest(
            id: request.identifier,
            owner: (info[Self.ownerKey] as? String).flatMap(NotificationOwner.init(rawValue:))
                ?? NotificationOwner(identifier: request.identifier),
            fireDate: repeats ? Self.nextDate(of: request.trigger, now: now)
                : stampedDate ?? Self.nextDate(of: request.trigger, now: now),
            repeats: repeats
        )
    }

    private static func nextDate(of trigger: UNNotificationTrigger?, now: Date) -> Date? {
        // No trigger means the system delivers it at once.
        guard let trigger else { return now }
        if let interval = trigger as? UNTimeIntervalNotificationTrigger {
            return now.addingTimeInterval(interval.timeInterval)
        }
        if let calendar = trigger as? UNCalendarNotificationTrigger {
            return Calendar.current.nextDate(
                after: now,
                matching: calendar.dateComponents,
                matchingPolicy: .nextTime
            )
        }
        return nil
    }
}

/// The part of the notification center the gate uses. Tests supply their own.
protocol NotificationGateCenter: Sendable {
    func pending() async -> [GatedNotification]
    func add(_ notification: GatedNotification) async throws
    /// Hands the request to the system before returning.
    func addNow(_ notification: GatedNotification, completion: (@Sendable ((any Error)?) -> Void)?)
    func removePending(ids: [String])
}

struct SystemNotificationGateCenter: NotificationGateCenter {
    func pending() async -> [GatedNotification] {
        await UNUserNotificationCenter.current().pendingNotificationRequests().map { GatedNotification($0) }
    }

    func add(_ notification: GatedNotification) async throws {
        try await UNUserNotificationCenter.current().add(notification.request)
    }

    func addNow(_ notification: GatedNotification, completion: (@Sendable ((any Error)?) -> Void)?) {
        UNUserNotificationCenter.current().add(notification.request, withCompletionHandler: completion)
    }

    func removePending(ids: [String]) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }
}

/// Where deferred notifications are remembered between launches: identifier,
/// owner and fire date only.
struct NotificationDeferralStore: Sendable {
    static let defaultsKey = "lifeboard.notifications.deferred.v1"

    var load: @Sendable () -> [NotificationBudgetRequest]
    var save: @Sendable ([NotificationBudgetRequest]) -> Void

    static let none = NotificationDeferralStore(load: { [] }, save: { _ in })

    static let standard = NotificationDeferralStore(
        load: {
            guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return [] }
            return (try? JSONDecoder().decode([NotificationBudgetRequest].self, from: data)) ?? []
        },
        save: { requests in
            guard requests.isEmpty == false, let data = try? JSONEncoder().encode(requests) else {
                UserDefaults.standard.removeObject(forKey: defaultsKey)
                return
            }
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    )
}
