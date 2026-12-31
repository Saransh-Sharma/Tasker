import UserNotifications
@testable import LifeBoard

/// Keeps one request per identifier, as the system center does.
final class FakeGateCenter: NotificationGateCenter, @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [String: GatedNotification] = [:]
    private var added: [String] = []

    init(_ notifications: [GatedNotification] = []) {
        notifications.forEach { requests[$0.request.identifier] = $0 }
    }

    var ids: [String] { lock.withLock { requests.keys.sorted() } }

    var notifications: [GatedNotification] { lock.withLock { Array(requests.values) } }

    func addCount(of id: String) -> Int {
        lock.withLock { added.filter { $0 == id }.count }
    }

    func pending() async -> [GatedNotification] {
        lock.withLock { Array(requests.values) }
    }

    func add(_ notification: GatedNotification) async throws {
        insert(notification)
    }

    func addNow(_ notification: GatedNotification, completion: (@Sendable ((any Error)?) -> Void)?) {
        insert(notification)
        completion?(nil)
    }

    func removePending(ids: [String]) {
        lock.withLock { ids.forEach { requests[$0] = nil } }
    }

    private func insert(_ notification: GatedNotification) {
        lock.withLock {
            requests[notification.request.identifier] = notification
            added.append(notification.request.identifier)
        }
    }
}
