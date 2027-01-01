import Foundation
import LifeBoardContracts

/// The last filing, kept so its Undo works after leaving the Inbox or closing
/// the app. The receipt holds ids only; the captured words wait in a file of
/// their own until the receipt ends.
@MainActor
struct InboxFiledReceipts {
    struct Filed: Equatable {
        let mutation: InboxTriageMutation
        let capture: PendingCapture
        let message: String
        let filedAt: Date
        var observation: UUID?
    }

    private struct UndoToken: Codable {
        let filedCaptureID: UUID
        let taskID: UUID
    }

    let receipts: DurableReceiptStore
    let shelf: URL

    static var live: InboxFiledReceipts? {
        PendingCaptureInbox.filedURL.map { InboxFiledReceipts(receipts: .shared, shelf: $0) }
    }

    func keep(_ mutation: InboxTriageMutation, of capture: PendingCapture, message: String, observation: UUID? = nil) {
        forget()
        guard case let .commitCapture(captureID, taskID) = mutation,
              let token = DurableReceipt.encodeToken(UndoToken(filedCaptureID: captureID, taskID: taskID)),
              write(capture) else { return }
        receipts.add(DurableReceipt(id: observation ?? UUID(), source: .plan, message: message, appliedAt: receipts.now, undoToken: token))
    }

    /// Nil once the receipt has expired; the words go with it.
    func latest() -> Filed? {
        guard let receipt = receipts.latest(for: .plan), let token = receipt.decodeToken(UndoToken.self),
              let capture = PendingCaptureInbox.read(from: shelf).first(where: { $0.id == token.filedCaptureID }) else {
            forget()
            return nil
        }
        return Filed(
            mutation: .commitCapture(captureID: token.filedCaptureID, createdTaskID: token.taskID),
            capture: capture,
            message: receipt.message,
            filedAt: receipt.appliedAt,
            observation: receipt.id
        )
    }

    /// Run at launch. The file's own date decides, because neither it nor the
    /// receipt can be read while the phone is locked.
    static func purgeExpired(shelf: URL? = PendingCaptureInbox.filedURL, now: Date = Date()) {
        guard let shelf,
              let attributes = try? FileManager.default.attributesOfItem(atPath: shelf.path),
              let filedAt = attributes[.modificationDate] as? Date,
              filedAt.addingTimeInterval(DurableReceipt.defaultLifetime) <= now else { return }
        try? FileManager.default.removeItem(at: shelf)
    }

    private func write(_ capture: PendingCapture) -> Bool {
        guard let data = try? JSONEncoder().encode([capture]) else { return false }
        return (try? data.write(to: shelf, options: [.atomic, .completeFileProtection])) != nil
    }

    func forget() {
        if let receipt = receipts.latest(for: .plan), receipt.decodeToken(UndoToken.self) != nil {
            receipts.remove(receipt.id)
        }
        if FileManager.default.fileExists(atPath: shelf.path) {
            try? FileManager.default.removeItem(at: shelf)
        }
    }
}
