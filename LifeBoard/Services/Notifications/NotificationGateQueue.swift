import Foundation

/// One edit to the pending notifications: removals first, then additions.
struct NotificationGateChange: Sendable {
    struct Addition: Sendable {
        let notification: GatedNotification
        let owner: NotificationOwner
        /// The system already has it, so adding it again could deliver it twice.
        var isHandedOver = false
        /// Called once the system accepts or refuses it, never when deferred.
        var completion: (@Sendable ((any Error)?) -> Void)?

        var id: String { notification.request.identifier }
    }

    private(set) var clearedOwners: Set<NotificationOwner> = []
    private(set) var removedIDs: Set<String> = []
    private(set) var additions: [Addition] = []

    mutating func clear(_ owner: NotificationOwner) {
        clearedOwners.insert(owner)
        additions.removeAll { $0.owner == owner }
    }

    mutating func remove(_ ids: [String]) {
        removedIDs.formUnion(ids)
        additions.removeAll { ids.contains($0.id) }
    }

    mutating func add(_ addition: Addition) {
        additions.removeAll { $0.id == addition.id }
        additions.append(addition)
    }
}

/// Runs the gate's work strictly in the order it was asked for, including work
/// asked for by code that cannot wait. Edits sent in a burst share one pass.
final class NotificationGateQueue: @unchecked Sendable {
    private final class Batch: @unchecked Sendable {
        /// Guarded by the queue's lock.
        var change = NotificationGateChange()
    }

    private let lock = NSLock()
    private var tail: Task<Void, Never>?
    private var openBatch: Batch?

    func run<Value: Sendable>(_ operation: @escaping @Sendable () async -> Value) -> Task<Value, Never> {
        lock.withLock {
            // Later edits must not join a batch that runs before this.
            openBatch = nil
            return enqueue(operation)
        }
    }

    /// Adds to the waiting batch, or starts one. Returns the new batch's task.
    @discardableResult
    func submit(
        _ edit: (inout NotificationGateChange) -> Void,
        apply: @escaping @Sendable (NotificationGateChange) async -> Void
    ) -> Task<Void, Never>? {
        lock.withLock {
            if let openBatch {
                edit(&openBatch.change)
                return nil
            }
            let batch = Batch()
            edit(&batch.change)
            openBatch = batch
            return enqueue { [weak self] in
                guard let self else { return }
                await apply(self.close(batch))
            }
        }
    }

    private func close(_ batch: Batch) -> NotificationGateChange {
        lock.withLock {
            if openBatch === batch { openBatch = nil }
            return batch.change
        }
    }

    /// Call with the lock held.
    private func enqueue<Value: Sendable>(
        _ operation: @escaping @Sendable () async -> Value
    ) -> Task<Value, Never> {
        let previous = tail
        let task = Task {
            _ = await previous?.value
            return await operation()
        }
        tail = Task { _ = await task.value }
        return task
    }
}
