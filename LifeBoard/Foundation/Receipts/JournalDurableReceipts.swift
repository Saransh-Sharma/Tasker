import Foundation
import LifeBoardContracts
import LifeBoardDomain
import LifeBoardPersistence
import LifeBoardUI

/// What a journal receipt needs to find its record again: ids and recording
/// file names, never words.
struct JournalUndoToken: Codable, Equatable {
    enum Change: String, Codable {
        case savedEntry, deletedEntry, deletedDay
    }

    let change: Change
    let dayID: UUID
    var blockID: UUID?
    var createdDay = false
    var audioPaths: Set<String> = []
}

/// Deleted entries whose receipt is still up, keyed by receipt.
///
/// In memory only: deleted words are never written back to disk to keep an
/// Undo alive, so after a relaunch a delete is final and its receipt goes.
@MainActor
enum JournalRemovedContent {
    enum Item {
        case entry(JournalBlockDeletion)
        case day(JournalDayValue)

        var heldAudio: Set<String> {
            switch self {
            case .entry(let removed): removed.heldAudio
            case .day(let day): day.audioRelativePaths
            }
        }
    }

    static var items: [UUID: Item] = [:]
}

extension JournalStore {
    // MARK: Actions that leave a durable receipt

    /// The composer plays the haptic and shows a failed save itself.
    @discardableResult
    func saveEntry(
        _ text: String, promptID: String?, receipts: DurableReceiptStore
    ) async -> Bool {
        guard let entry = await appendText(text, promptID: promptID) else { return false }
        leaveReceipt(
            ReceiptCopy.journalEntrySaved,
            token: JournalUndoToken(
                change: .savedEntry, dayID: entry.dayID, blockID: entry.blockID, createdDay: entry.createdDay
            ),
            in: receipts
        )
        return true
    }

    func deleteEntry(dayID: UUID, blockID: UUID, receipts: DurableReceiptStore) async {
        guard let removed = await deleteBlock(dayID: dayID, blockID: blockID) else {
            Haptic.fail.play()
            // "Try again" on the alert ends in the same receipt.
            if errorMessage != nil {
                errorRetry = { [weak self] in
                    await self?.deleteEntry(dayID: dayID, blockID: blockID, receipts: receipts)
                }
            }
            return
        }
        Haptic.commit.play()
        leaveReceipt(
            ReceiptCopy.journalEntryDeleted,
            token: JournalUndoToken(
                change: .deletedEntry, dayID: dayID, blockID: blockID, audioPaths: removed.heldAudio
            ),
            removed: .entry(removed),
            in: receipts
        )
    }

    func deleteDay(_ day: JournalDayValue, receipts: DurableReceiptStore) async {
        let latest = today?.id == day.id ? today : allDays.first(where: { $0.id == day.id })
        guard let removed = await delete(latest ?? day) else {
            Haptic.fail.play()
            errorRetry = { [weak self] in await self?.deleteDay(day, receipts: receipts) }
            return
        }
        Haptic.commit.play()
        leaveReceipt(
            ReceiptCopy.journalDayDeleted,
            token: JournalUndoToken(change: .deletedDay, dayID: removed.id, audioPaths: removed.audioRelativePaths),
            removed: .day(removed),
            in: receipts
        )
    }

    private func leaveReceipt(
        _ message: String,
        token: JournalUndoToken,
        removed: JournalRemovedContent.Item? = nil,
        in receipts: DurableReceiptStore
    ) {
        let receipt = DurableReceipt(
            source: .journal,
            message: message,
            appliedAt: receipts.now,
            undoToken: DurableReceipt.encodeToken(token)
        )
        JournalRemovedContent.items[receipt.id] = removed
        for replaced in receipts.add(receipt) { receiptEnded(replaced) }
    }

    // MARK: Undo and what follows a receipt

    func undo(_ receipt: DurableReceipt, receipts: DurableReceiptStore) async -> DurableReceiptUndoOutcome {
        // The screen may have just come back, or another screen may have
        // written since, so read the journal before judging or changing it.
        errorMessage = nil
        await load()
        guard errorMessage == nil else { return .failed }
        return await receipts.undo(
            receipt.id,
            stillCurrent: { self.canUndo(receipt) },
            perform: { await self.takeBack(receipt) }
        )
    }

    /// Ends the hold on a receipt's recordings once its Undo is over.
    func receiptEnded(_ receipt: DurableReceipt) {
        JournalRemovedContent.items[receipt.id] = nil
        guard let token = receipt.decodeToken(JournalUndoToken.self), token.audioPaths.isEmpty == false else { return }
        // After a relaunch nothing is held, and only held files are purged.
        JournalHeldAudio.hold(token.audioPaths)
        purgeHeldAudio(token.audioPaths)
    }

    /// For a receipt with no durable twin (mood, title): only one shows at a time.
    func endDurableReceipt(in receipts: DurableReceiptStore) {
        guard let receipt = receipts.latest(for: .journal) else { return }
        receipts.remove(receipt.id)
        receiptEnded(receipt)
    }

    /// Run after `load()` when the journal opens. Drops receipts that expired
    /// while it was closed or can no longer be undone, with their recordings.
    func settleReceipts(in receipts: DurableReceiptStore) {
        // A journal that could not be read proves nothing about its receipts.
        guard errorMessage == nil else { return }
        for expired in receipts.purgeExpired(source: .journal) { receiptEnded(expired) }
        if let receipt = receipts.latest(for: .journal), canUndo(receipt) == false {
            receipts.remove(receipt.id)
            receiptEnded(receipt)
        }
        for (id, item) in JournalRemovedContent.items where receipts.contains(id) == false {
            JournalRemovedContent.items[id] = nil
            purgeHeldAudio(item.heldAudio)
        }
    }

    private func canUndo(_ receipt: DurableReceipt) -> Bool {
        guard let token = receipt.decodeToken(JournalUndoToken.self) else { return false }
        let day = today?.id == token.dayID ? today : allDays.first(where: { $0.id == token.dayID })
        switch token.change {
        case .savedEntry:
            guard let block = day?.blocks.first(where: { $0.id == token.blockID }) else { return false }
            return block.updatedAt <= receipt.appliedAt
        case .deletedEntry:
            return day != nil && JournalRemovedContent.items[receipt.id] != nil
        case .deletedDay:
            // Writing on that date since is fine: `restoreDay` joins the two.
            return JournalRemovedContent.items[receipt.id] != nil
        }
    }

    private func takeBack(_ receipt: DurableReceipt) async -> Bool {
        let succeeded: Bool
        switch JournalRemovedContent.items[receipt.id] {
        case .entry(let removed): succeeded = await restoreBlock(removed)
        case .day(let removed): succeeded = await restoreDay(removed)
        case nil:
            guard let token = receipt.decodeToken(JournalUndoToken.self), let blockID = token.blockID else { return false }
            succeeded = await undoText(
                JournalTextEntry(dayID: token.dayID, blockID: blockID, createdDay: token.createdDay)
            )
        }
        if succeeded { JournalRemovedContent.items[receipt.id] = nil }
        return succeeded
    }
}
