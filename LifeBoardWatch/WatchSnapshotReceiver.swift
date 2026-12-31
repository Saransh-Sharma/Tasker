import LifeBoardContracts
import Foundation
import Combine
import WidgetKit

#if canImport(WatchConnectivity)
@preconcurrency import WatchConnectivity

/// The only WCSession delegate in the Watch app. Snapshot delivery and private
/// Journal capture share this coordinator so neither feature replaces the
/// other's delegate during relaunch or background delivery.
@MainActor
final class WatchSnapshotReceiver: NSObject, ObservableObject {
    static let shared = WatchSnapshotReceiver()

    @Published private(set) var isReachable = false
    @Published private(set) var activationState: WCSessionActivationState = .notActivated
    var onReceipt: ((WatchCaptureReceipt) -> Void)?

    private override init() { super.init() }

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func transfer(_ envelope: WatchCaptureEnvelope) throws {
        guard WCSession.isSupported() else { return }
        WCSession.default.transferUserInfo(
            try envelope.userInfoPayload(namespace: .lifeBoard)
        )
    }

    func transferAudio(fileURL: URL, envelope: WatchCaptureEnvelope) throws {
        guard WCSession.isSupported() else { return }
        WCSession.default.transferFile(
            fileURL,
            metadata: try envelope.userInfoPayload(namespace: .lifeBoard)
        )
    }

    func transferBehaviorOccurrence(_ command: BehaviorOccurrenceActionCommand) throws {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
            throw CocoaError(.fileWriteUnknown)
        }
        WCSession.default.transferUserInfo(try command.watchUserInfoPayload())
    }

    func transferFasting(_ command: FastingWatchCommand) throws {
        guard WCSession.isSupported() else { return }
        WCSession.default.transferUserInfo(try command.watchUserInfoPayload())
    }

    func transferRoutine(_ command: RoutineWatchCommand) throws {
        guard WCSession.isSupported() else { return }
        WCSession.default.transferUserInfo(try command.watchUserInfoPayload())
    }

    private func copySnapshot(from sourceURL: URL, fileName: String) {
        guard let destinationURL = destinationURL(for: fileName) else { return }
        do {
            let data = try Data(contentsOf: sourceURL)
            if fileName == AppGroupConstants.taskListSnapshotFileName {
                let next = try JSONDecoder().decode(TaskListWidgetSnapshot.self, from: data)
                if let current = try? JSONDecoder().decode(TaskListWidgetSnapshot.self, from: Data(contentsOf: destinationURL)),
                   current.updatedAt > next.updatedAt { return }
            }
            try data.write(to: destinationURL, options: .atomic)
            if fileName == AppGroupConstants.taskListSnapshotFileName,
               let backupURL = AppGroupConstants.taskListSnapshotBackupURL {
                try? data.write(to: backupURL, options: .atomic)
            }
            WidgetCenter.shared.reloadAllTimelines()
            NotificationCenter.default.post(name: .lifeboardWatchSnapshotUpdated, object: nil)
        } catch {
            // Existing snapshots remain visible and are clearly marked stale.
        }
    }

    private func destinationURL(for fileName: String) -> URL? {
        switch fileName {
        case AppGroupConstants.taskListSnapshotFileName: AppGroupConstants.taskListSnapshotURL
        case AppGroupConstants.snapshotFileName: AppGroupConstants.snapshotURL
        default: nil
        }
    }
}

extension WatchSnapshotReceiver: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.activationState = activationState
            self.isReachable = reachable
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in self.isReachable = reachable }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let fileName = file.metadata?["snapshotFileName"] as? String else { return }
        let temporaryCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.copyItem(at: file.fileURL, to: temporaryCopy)
            Task { @MainActor in
                self.copySnapshot(from: temporaryCopy, fileName: fileName)
                try? FileManager.default.removeItem(at: temporaryCopy)
            }
        } catch { }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if let data = userInfo[BehaviorOccurrenceAcknowledgement.key] as? Data,
           let receipt = try? JSONDecoder().decode(BehaviorOccurrenceAcknowledgement.self, from: data) {
            Task { @MainActor in WatchHabitTransfers.shared.receive(receipt) }
            return
        }
        guard let receipt = try? WatchCaptureReceipt.decoded(
            from: userInfo,
            namespace: .lifeBoard,
            acceptingLegacyNamespaces: []
        ) else { return }
        Task { @MainActor in self.onReceipt?(receipt) }
    }
}
#else
@MainActor
final class WatchSnapshotReceiver: ObservableObject {
    static let shared = WatchSnapshotReceiver()
    @Published private(set) var isReachable = false
    var onReceipt: ((WatchCaptureReceipt) -> Void)?
    func activate() {}
    func transfer(_ envelope: WatchCaptureEnvelope) throws {}
    func transferAudio(fileURL: URL, envelope: WatchCaptureEnvelope) throws {}
    func transferBehaviorOccurrence(_ command: BehaviorOccurrenceActionCommand) throws {}
    func transferFasting(_ command: FastingWatchCommand) throws {}
    func transferRoutine(_ command: RoutineWatchCommand) throws {}
}
#endif

extension Notification.Name {
    static let lifeboardWatchSnapshotUpdated = Notification.Name("LifeBoardWatchSnapshotUpdated")
}

/// A separate protected outbox for habit taps. A successful WCSession enqueue
/// says only that the tap is pending. The paired phone confirms persistence.
@MainActor
final class WatchHabitTransfers: ObservableObject {
    static let shared = WatchHabitTransfers()
    struct Item: Codable, Identifiable {
        var id: UUID { command.commandID }
        let command: BehaviorOccurrenceActionCommand
        let title: String
        let amount: String?
        var state: BehaviorOccurrenceAcknowledgement.State?

        var dateLabel: String {
            guard let origin = command.origin else { return "" }
            var format = Date.FormatStyle().month(.abbreviated).day()
            format.timeZone = TimeZone(identifier: origin.timezoneID) ?? .current
            return origin.scheduledAt.formatted(format)
        }
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var unavailable = false
    private let url: URL

    private init() {
        url = URL.applicationSupportDirectory.appendingPathComponent("WatchHabitTaps-v1.json")
        reload()
    }

    func reload() {
        do {
            items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: url))
            unavailable = false
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            items = []
            unavailable = false
        } catch {
            items = []
            unavailable = true
        }
    }

    func visible(in workspace: UUID?) -> [Item] {
        guard let workspace else { return [] }
        return items.filter { $0.command.origin?.workspaceID == workspace }
    }

    func enqueue(_ command: BehaviorOccurrenceActionCommand, habit: TaskListWidgetHabitPrimary) throws {
        guard let origin = command.origin, !unavailable,
              origin.workspaceID == TaskListWidgetSnapshot.load().behaviorWorkspaceID,
              !visible(in: origin.workspaceID).contains(where: {
                  $0.state == nil && $0.command.occurrenceID == command.occurrenceID
              }) else { throw CocoaError(.fileWriteUnknown) }
        let amount: String?
        if let before = origin.amountBefore, let after = origin.amountAfter {
            let timed = habit.targetIsTimed == true
            let delta = (after - before) / (timed ? 60 : 1)
            let unit = timed ? "min" : habit.targetUnit ?? ""
            amount = "+\(delta.formatted()) \(unit)"
        } else { amount = nil }
        let item = Item(command: command, title: habit.title, amount: amount)
        let remaining = items.filter {
            $0.command.origin?.workspaceID != origin.workspaceID || $0.state == nil
        }
        try store([item] + remaining)
        // Keep the row on disk if connectivity is temporarily unavailable.
        try? WatchSnapshotReceiver.shared.transferBehaviorOccurrence(command)
    }

    func retry(_ item: Item) throws {
        guard item.state == nil, items.contains(where: { $0.id == item.id && $0.state == nil }),
              item.command.origin?.workspaceID == TaskListWidgetSnapshot.load().behaviorWorkspaceID
        else { return }
        try WatchSnapshotReceiver.shared.transferBehaviorOccurrence(item.command)
    }

    func receive(_ receipt: BehaviorOccurrenceAcknowledgement) {
        if unavailable { reload() }
        var next = items
        guard let index = next.firstIndex(where: {
            $0.id == receipt.commandID && $0.command.origin?.workspaceID == receipt.workspaceID && $0.state == nil
        }) else { return }
        next[index].state = receipt.state
        do {
            try store(next)
            if receipt.state == .saved, receipt.workspaceID == TaskListWidgetSnapshot.load().behaviorWorkspaceID {
                WatchHaptics.success()
            }
        } catch { return }
    }

    func dismiss(_ id: UUID) {
        try? store(items.filter { $0.id != id || $0.state == nil })
    }

    private func store(_ next: [Item]) throws {
        guard !unavailable else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: url, options: [.atomic, .completeFileProtection])
        var protectedURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try protectedURL.setResourceValues(values)
        items = next
    }
}
