import Foundation
import Observation

/// Receipts on disk, one per feature, so Undo survives leaving the screen and
/// relaunching. A missing or corrupt file is an empty store.
@MainActor
@Observable
final class DurableReceiptStore {
    static let shared = DurableReceiptStore()

    private var receipts: [DurableReceipt] = []
    @ObservationIgnored private var hasRead = false
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let clock: @MainActor () -> Date

    init(directory: URL? = nil, clock: @escaping @MainActor () -> Date = { Date() }) {
        self.directory = directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("LifeBoardReceipts", isDirectory: true)
        self.clock = clock
        readIfNeeded()
    }

    var now: Date { clock() }

    var fileURL: URL { directory.appendingPathComponent("receipts.json") }

    func latest(for source: DurableReceiptSource) -> DurableReceipt? {
        let now = self.now
        return receipts
            .filter { $0.source == source && $0.expiresAt > now }
            .max { $0.appliedAt < $1.appliedAt }
    }

    func contains(_ id: UUID) -> Bool { receipts.contains { $0.id == id } }

    /// Returns the receipts this one replaced, so their owner can clean up.
    @discardableResult
    func add(_ receipt: DurableReceipt) -> [DurableReceipt] {
        readIfNeeded()
        let replaced = take { $0.source == receipt.source }
        receipts.append(receipt)
        write()
        return replaced
    }

    @discardableResult
    func remove(_ id: UUID) -> DurableReceipt? {
        let removed = take { $0.id == id }.first
        if removed != nil { write() }
        return removed
    }

    /// Returns what expired, so its owner can clean up. Pass `source` unless
    /// the caller cleans up for every feature.
    @discardableResult
    func purgeExpired(source: DurableReceiptSource? = nil, now: Date? = nil) -> [DurableReceipt] {
        readIfNeeded()
        let now = now ?? self.now
        let expired = take { $0.expiresAt <= now && (source == nil || $0.source == source) }
        if expired.isEmpty == false { write() }
        return expired
    }

    /// Runs `perform` only while the receipt is live and `stillCurrent` holds.
    /// A late Undo over newer changes is refused, and its receipt goes.
    func undo(
        _ id: UUID,
        stillCurrent: @MainActor () async -> Bool,
        perform: @MainActor () async -> Bool
    ) async -> DurableReceiptUndoOutcome {
        guard let receipt = receipts.first(where: { $0.id == id }), receipt.expiresAt > now else {
            remove(id)
            return .expired
        }
        guard await stillCurrent() else {
            remove(id)
            return .changedSince
        }
        guard await perform() else { return .failed }
        remove(id)
        return .undone
    }

    // MARK: File

    private func take(where matches: (DurableReceipt) -> Bool) -> [DurableReceipt] {
        let taken = receipts.filter(matches)
        if taken.isEmpty == false { receipts.removeAll(where: matches) }
        return taken
    }

    /// The file cannot be read while the device is locked, so a failed read is
    /// tried again later instead of counting as empty.
    private func readIfNeeded() {
        guard hasRead == false else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            hasRead = true
            return
        }
        guard let data = try? Data(contentsOf: fileURL) else { return }
        hasRead = true
        let stored = (try? JSONDecoder().decode([DurableReceipt].self, from: data)) ?? []
        if stored.isEmpty == false { receipts = stored }
    }

    /// A failed write only costs the receipt its relaunch; it still works in
    /// memory.
    private func write() {
        guard receipts.isEmpty == false else {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }
        guard let data = try? JSONEncoder().encode(receipts) else { return }
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }
}
