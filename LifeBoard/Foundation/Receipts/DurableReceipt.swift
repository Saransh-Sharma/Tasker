import Foundation

/// The feature a receipt belongs to. Raw values are written to disk.
enum DurableReceiptSource: String, Codable, CaseIterable, Sendable {
    case journal, habits, track, home, plan, tasks, eva
}

/// A receipt that outlives its screen.
///
/// `message` and `detail` are the words on the bar. `undoToken` is JSON only
/// the owning feature reads. It names records (ids, file names) and never holds
/// what a person wrote; it is a string so the file can be checked for that.
struct DurableReceipt: Codable, Equatable, Identifiable, Sendable {
    static let defaultLifetime: TimeInterval = 30 * 60

    let id: UUID
    let source: DurableReceiptSource
    let message: String
    let detail: String?
    let appliedAt: Date
    let expiresAt: Date
    let undoToken: String?

    init(
        id: UUID = UUID(),
        source: DurableReceiptSource,
        message: String,
        detail: String? = nil,
        appliedAt: Date = Date(),
        lifetime: TimeInterval = DurableReceipt.defaultLifetime,
        undoToken: String? = nil
    ) {
        self.id = id
        self.source = source
        self.message = message
        self.detail = detail
        self.appliedAt = appliedAt
        self.expiresAt = appliedAt.addingTimeInterval(lifetime)
        self.undoToken = undoToken
    }

    static func encodeToken(_ value: some Encodable) -> String? {
        (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) }
    }

    func decodeToken<Value: Decodable>(_ type: Value.Type) -> Value? {
        undoToken.flatMap { try? JSONDecoder().decode(type, from: Data($0.utf8)) }
    }
}

enum DurableReceiptUndoOutcome: Equatable, Sendable {
    case undone
    /// Something was written on the record since; undoing would lose it.
    case changedSince
    case expired
    /// The write did not take. The receipt stays, so Undo can be tried again.
    case failed
}
