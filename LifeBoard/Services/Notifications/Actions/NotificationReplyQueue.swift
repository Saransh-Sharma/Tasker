import Foundation
import UserNotifications

/// An answer waiting for the app's data to open. It holds identifiers and
/// dates only, never what the notification said.
struct QueuedNotificationReply: Codable, Equatable, Identifiable, Sendable {
    /// Matches how far back habit days and doses are kept ready.
    static let lifetime: TimeInterval = 14 * 24 * 60 * 60

    /// The notification, the button and the delivery. A daily reminder keeps
    /// one identifier for ever, so without the delivery only its first answer
    /// would ever count.
    let id: String
    let reply: NotificationReply
    let notificationID: String
    /// The moment the reminder was about: its first delivery, however often it
    /// was put off.
    let aboutAt: Date
    let answeredAt: Date
    /// The task, habit or focus session. Nil for a dose, whose notification
    /// identifies it, and for the evening, which has `taskIDs`.
    let subjectID: UUID?
    let taskIDs: [UUID]

    init(_ reply: NotificationReply, to request: UNNotificationRequest, deliveredAt: Date, answeredAt: Date) {
        let info = request.content.userInfo
        id = "\(request.identifier)|\(reply.rawValue)|\(Int(deliveredAt.timeIntervalSince1970))"
        self.reply = reply
        notificationID = request.identifier
        aboutAt = LaterReminder.about(info) ?? deliveredAt
        self.answeredAt = answeredAt
        let key: String? = switch reply {
        case .completeTask: LocalNotificationRequest.UserInfoKey.taskID
        case .habitDone, .habitSmall: "habitID"
        case .focusMoreTime, .focusMarkDone: "focusSessionID"
        default: nil
        }
        subjectID = key.flatMap { info[$0] as? String }.flatMap(UUID.init(uuidString:))
        taskIDs = EveningReminder.taskIDs(in: info)
    }
}

/// Answers on disk. One is written before anything else happens, so it survives
/// the app being stopped before its data opened.
final class NotificationReplyQueue: @unchecked Sendable {
    private struct Contents: Codable {
        var waiting: [QueuedNotificationReply] = []
        /// Applied, so a second delivery of the same answer does nothing.
        var finishedIDs: [String] = []
    }

    static let shared = NotificationReplyQueue()
    private static let rememberedCount = 200

    private let fileURL: URL
    private let lock = NSLock()
    private var contents: Contents?

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("LifeBoardNotificationReplies", isDirectory: true)
                .appendingPathComponent("replies.json")
    }

    var waiting: [QueuedNotificationReply] { lock.withLock { read().waiting } }

    /// False when this answer is already waiting or was already applied.
    @discardableResult
    func add(_ reply: QueuedNotificationReply) -> Bool {
        lock.withLock {
            var next = read()
            guard next.finishedIDs.contains(reply.id) == false,
                  next.waiting.contains(where: { $0.id == reply.id }) == false else { return false }
            next.waiting.append(reply)
            write(next)
            return true
        }
    }

    func finish(_ id: String) {
        lock.withLock {
            var next = read()
            next.waiting.removeAll { $0.id == id }
            next.finishedIDs = Array((next.finishedIDs + [id]).suffix(Self.rememberedCount))
            write(next)
        }
    }

    /// Call with the lock held. A file that exists but cannot be read is tried
    /// again next time instead of counting as empty for good.
    private func read() -> Contents {
        if let contents { return contents }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return Contents() }
        guard let data = try? Data(contentsOf: fileURL) else { return Contents() }
        let stored = (try? JSONDecoder().decode(Contents.self, from: data)) ?? Contents()
        contents = stored
        return stored
    }

    /// Call with the lock held. Readable while locked, because that is when
    /// most answers are given.
    private func write(_ next: Contents) {
        contents = next
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        guard let data = try? JSONEncoder().encode(next),
              (try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else {
            // It still runs from memory while the app lives.
            logError(event: "notification_reply_unsaved", message: "Could not store a notification answer")
            return
        }
    }
}

/// Applies waiting answers, oldest first, each at most once.
@MainActor
final class NotificationReplyDrain {
    enum Outcome { case applied, impossible, retryLater }

    private let queue: NotificationReplyQueue
    private let now: () -> Date
    private var current: Task<Int, Never>?

    init(queue: NotificationReplyQueue, now: @escaping () -> Date = { Date() }) {
        self.queue = queue
        self.now = now
    }

    /// Returns once every answer that was waiting has been tried, and says how
    /// many were applied.
    @discardableResult
    func run(_ apply: @escaping @MainActor (QueuedNotificationReply) async -> Outcome) async -> Int {
        // An answer added while a pass runs may have been too late for it.
        while let current { _ = await current.value }
        let pass = Task { @MainActor in
            let count = await self.applyAll(apply)
            self.current = nil
            return count
        }
        current = pass
        return await pass.value
    }

    private func applyAll(_ apply: @MainActor (QueuedNotificationReply) async -> Outcome) async -> Int {
        var appliedCount = 0
        var tried: Set<String> = []
        while let reply = queue.waiting.first(where: { tried.contains($0.id) == false }) {
            tried.insert(reply.id)
            if now().timeIntervalSince(reply.answeredAt) < QueuedNotificationReply.lifetime {
                switch await apply(reply) {
                case .applied: appliedCount += 1
                case .impossible: break
                case .retryLater: continue
                }
            }
            queue.finish(reply.id)
        }
        return appliedCount
    }
}
