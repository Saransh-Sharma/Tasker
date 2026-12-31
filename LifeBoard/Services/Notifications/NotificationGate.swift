import Foundation
import UserNotifications

/// The one way local notifications are scheduled. iOS keeps 64 pending per app
/// and drops the rest without a trace, so every owner's requests are planned
/// together here and the ones that do not fit are remembered.
///
/// A deferred request is remembered without its words, so it cannot be put
/// back from here. When there is room again its owner is asked to schedule
/// again, through the refill registered for it.
actor NotificationGate {
    /// Schedules the owner's notifications again; false when it cannot yet.
    typealias Refill = @Sendable () async -> Bool

    private let center: any NotificationGateCenter
    private let store: NotificationDeferralStore
    private let limit: Int
    private let now: @Sendable () -> Date
    private let refills: [NotificationOwner: Refill]
    private let queue = NotificationGateQueue()

    /// What the center holds, read again after every change.
    private var mirror: [String: NotificationBudgetRequest]?
    private var deferred: [String: NotificationBudgetRequest]
    private var isRefilling = false

    init(
        center: any NotificationGateCenter,
        store: NotificationDeferralStore = .none,
        limit: Int = NotificationBudgetPlanner.limit,
        now: @escaping @Sendable () -> Date = { Date() },
        refills: [NotificationOwner: Refill] = [:]
    ) {
        self.center = center
        self.store = store
        self.limit = limit
        self.now = now
        self.refills = refills
        self.deferred = store.load().reduce(into: [:]) { $0[$1.id] = $1 }
    }

    var deferredRequests: [NotificationBudgetRequest] {
        deferred.values.sorted { $0.id < $1.id }
    }

    // MARK: Callers that can wait

    /// Replaces everything the owner has pending.
    nonisolated func replace(owner: NotificationOwner, with notifications: [GatedNotification]) async {
        await perform { change in
            change.clear(owner)
            notifications.forEach { change.add(.init(notification: $0, owner: owner)) }
        }
    }

    /// Replaces one record's notifications and leaves the owner's others.
    nonisolated func replace(
        owner: NotificationOwner,
        ids: [String],
        with notifications: [GatedNotification]
    ) async {
        await perform { change in
            change.remove(Self.ids(ids, of: owner))
            notifications.forEach { change.add(.init(notification: $0, owner: owner)) }
        }
    }

    nonisolated func remove(owner: NotificationOwner, ids: [String]) async {
        await replace(owner: owner, ids: ids, with: [])
    }

    nonisolated func cancelAll(owner: NotificationOwner) async {
        await replace(owner: owner, with: [])
    }

    /// Plans again with the current time, which may let a deferred one back.
    nonisolated func appDidBecomeActive() async {
        await queue.run { await self.refresh() }.value
        await returnDeferred()
    }

    // MARK: Callers that cannot wait

    /// `immediately` hands the request to the system before returning, for one
    /// made while the app may be suspended next. The plan follows.
    nonisolated func submit(
        _ request: UNNotificationRequest,
        owner: NotificationOwner,
        immediately: Bool = false,
        completion: (@Sendable ((any Error)?) -> Void)? = nil
    ) {
        let notification = GatedNotification(request)
        if immediately {
            let stamped = notification.stamped(owner: owner, now: now())
            center.addNow(stamped, completion: completion)
            submit { $0.add(.init(notification: stamped, owner: owner, isHandedOver: true)) }
        } else {
            submit { $0.add(.init(notification: notification, owner: owner, completion: completion)) }
        }
    }

    /// Removing needs no plan, so the system is told at once.
    nonisolated func submitRemoval(ids: [String]) {
        center.removePending(ids: ids)
        submit { $0.remove(ids) }
    }

    nonisolated func submitCancelAll(owner: NotificationOwner) {
        submit { $0.clear(owner) }
    }

    /// What is pending once every earlier change has been made.
    nonisolated func pendingRequests(completion: @escaping @Sendable ([UNNotificationRequest]) -> Void) {
        let center = center
        _ = queue.run { completion(await center.pending().map(\.request)) }
    }

    // MARK: Planning

    private nonisolated static func ids(_ ids: [String], of owner: NotificationOwner) -> [String] {
        ids.filter { [owner, .other].contains(NotificationOwner(identifier: $0)) }
    }

    private nonisolated func perform(_ edit: (inout NotificationGateChange) -> Void) async {
        var edited = NotificationGateChange()
        edit(&edited)
        let change = edited
        await queue.run { await self.apply(change) }.value
        await returnDeferred()
    }

    private nonisolated func submit(_ edit: (inout NotificationGateChange) -> Void) {
        guard let batch = queue.submit(edit, apply: { await self.apply($0) }) else { return }
        Task {
            await batch.value
            await self.returnDeferred()
        }
    }

    private func apply(_ change: NotificationGateChange) async {
        let instant = now()
        // A date that has passed belongs to one already delivered, or to a
        // repeating one whose next date has moved on.
        if mirror?.values.contains(where: { ($0.fireDate ?? .distantFuture) <= instant }) ?? true {
            await refresh()
        }
        var known = mirror ?? [:]
        let cleared = known.values.filter { change.clearedOwners.contains($0.owner) }.map(\.id)
        var removed = change.removedIDs.union(cleared)
        removed.forEach { known[$0] = nil }

        let additions = change.additions.map { addition in
            (addition, addition.notification.stamped(owner: addition.owner, now: instant))
        }
        for (addition, notification) in additions {
            known[addition.id] = notification.budgetRequest(now: instant)
        }
        let plan = NotificationBudgetPlanner.plan(requests: Array(known.values), now: instant, limit: limit)
        let dropped = Set(plan.drop.map(\.id))

        let addedIDs = Set(additions.map(\.0.id))
        deferred = deferred.filter { id, request in
            removed.contains(id) == false && addedIDs.contains(id) == false
                && change.clearedOwners.contains(request.owner) == false
                && (request.repeats || (request.fireDate ?? .distantFuture) > instant)
        }
        plan.drop.forEach { deferred[$0.id] = $0 }
        store.save(deferredRequests)

        removed.subtract(addedIDs)
        removed.formUnion(dropped)
        if removed.isEmpty == false {
            center.removePending(ids: removed.sorted())
        }
        var refusedCount = 0
        for (addition, notification) in additions
        where dropped.contains(addition.id) == false && addition.isHandedOver == false {
            do {
                try await center.add(notification)
                addition.completion?(nil)
            } catch {
                refusedCount += 1
                addition.completion?(error)
            }
        }
        await refresh()
        guard additions.isEmpty == false else { return }
        logInfo(
            event: "notification_budget_planned",
            message: "kept \(plan.keep.count - refusedCount), deferred \(deferred.count)",
            fields: ["refused_count": String(refusedCount)]
        )
    }

    private func refresh() async {
        let pending = await center.pending()
        let instant = now()
        mirror = pending.reduce(into: [:]) { $0[$1.request.identifier] = $1.budgetRequest(now: instant) }
    }

    // MARK: Deferred requests

    /// Runs outside the queue, because a refill schedules through the gate.
    private func returnDeferred() async {
        guard isRefilling == false, deferred.isEmpty == false else { return }
        let instant = now()
        // The system may have accepted a replacement while the process
        // was away. Never ask a feature to replace a live request with an
        // older deferred one, or keep an expired one indefinitely.
        let oldCount = deferred.count
        deferred = deferred.filter { id, request in
            mirror?[id] == nil && (request.repeats || (request.fireDate ?? .distantFuture) > instant)
        }
        if oldCount != deferred.count { store.save(deferredRequests) }
        guard !deferred.isEmpty else { return }
        let plan = NotificationBudgetPlanner.plan(
            requests: Array((mirror ?? [:]).values) + deferred.values,
            now: instant,
            limit: limit
        )
        let returning = Dictionary(grouping: plan.keep.filter { deferred[$0.id] != nil }, by: \.owner)
        isRefilling = true
        defer { isRefilling = false }
        for owner in returning.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let refill = refills[owner], let requests = returning[owner] else { continue }
            // Forgotten first: one the owner no longer wants must not be asked
            // for again, and one that is dropped again is remembered again.
            requests.forEach { deferred[$0.id] = nil }
            if await refill() == false {
                for request in requests where deferred[request.id] == nil && mirror?[request.id] == nil {
                    deferred[request.id] = request
                }
            }
            store.save(deferredRequests)
        }
    }
}
