import Foundation
import LifeBoardContracts
import LifeBoardDomain
import LifeBoardPersistence
import LifeBoardUI

/// What a journal receipt needs to find its record again: ids, never words.
struct JournalUndoToken: Codable, Equatable {
    enum Change: String, Codable {
        case savedEntry, deletedEntry, deletedDay, addedMedia
    }

    let change: Change
    let dayID: UUID
    var blockID: UUID?
    var createdDay = false
    /// The deleted day or entry in Recently deleted.
    var trashID: UUID?
    /// The photos or the recording that were added.
    var addedBlockIDs: [UUID]?
    /// The entry was written for an earlier day.
    var isPastDay: Bool?
}

extension JournalStore {
    // MARK: Actions that leave a durable receipt

    /// The composer plays the haptic and shows a failed save itself.
    @discardableResult
    func saveEntry(
        _ text: String, promptID: String?, receipts: DurableReceiptStore
    ) async -> Bool {
        guard let entry = await appendText(text, promptID: promptID) else { return false }
        leaveSavedReceipt(for: entry, in: receipts)
        return true
    }

    func leaveSavedReceipt(
        for entry: JournalTextEntry, in receipts: DurableReceiptStore, pilot: RetentionPilot = .shared
    ) {
        let action = leaveReceipt(
            ReceiptCopy.journalEntrySaved,
            token: JournalUndoToken(
                change: .savedEntry, dayID: entry.dayID, blockID: entry.blockID,
                createdDay: entry.createdDay, isPastDay: entry.isPastDay
            ),
            in: receipts
        )
        pilot.saved(.journal, token: action)
    }

    func deleteEntry(dayID: UUID, blockID: UUID, receipts: DurableReceiptStore) async {
        guard let item = await trashEntry(dayID: dayID, blockID: blockID) else {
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
            token: JournalUndoToken(change: .deletedEntry, dayID: dayID, blockID: blockID, trashID: item.id),
            in: receipts
        )
    }

    func deleteDay(_ day: JournalDayValue, receipts: DurableReceiptStore) async {
        guard let item = await trashDay(day) else {
            Haptic.fail.play()
            errorRetry = { [weak self] in await self?.deleteDay(day, receipts: receipts) }
            return
        }
        Haptic.commit.play()
        leaveReceipt(
            ReceiptCopy.journalDayDeleted,
            token: JournalUndoToken(change: .deletedDay, dayID: day.id, trashID: item.id),
            in: receipts
        )
    }

    /// Return only the fresh receipt nonce. Day and block IDs stay in the journal.
    @discardableResult
    func leaveReceipt(_ message: String, token: JournalUndoToken, in receipts: DurableReceiptStore) -> UUID {
        let receipt = DurableReceipt(
            source: .journal,
            message: message,
            appliedAt: receipts.now,
            undoToken: DurableReceipt.encodeToken(token)
        )
        receipts.add(receipt)
        return receipt.id
    }

    // MARK: Undo

    func undo(
        _ receipt: DurableReceipt, receipts: DurableReceiptStore, pilot: RetentionPilot = .shared
    ) async -> DurableReceiptUndoOutcome {
        // The screen may have just come back, or another screen may have
        // written since, so read the journal before judging or changing it.
        errorMessage = nil
        await load()
        guard errorMessage == nil else { return .failed }
        let outcome = await receipts.undo(
            receipt.id,
            stillCurrent: { self.canUndo(receipt) },
            perform: { await self.takeBack(receipt) }
        )
        if outcome == .undone { pilot.undo(receipt.id) }
        return outcome
    }

    /// For a receipt with no durable twin (mood, title): only one shows at a
    /// time. What was deleted stays in Recently deleted.
    func endDurableReceipt(in receipts: DurableReceiptStore) {
        guard let receipt = receipts.latest(for: .journal) else { return }
        receipts.remove(receipt.id)
    }

    /// Run after `load()` when the journal opens. Drops receipts that expired
    /// while it was closed or can no longer be undone.
    func settleReceipts(in receipts: DurableReceiptStore) {
        // A journal that could not be read proves nothing about its receipts.
        guard errorMessage == nil else { return }
        receipts.purgeExpired(source: .journal)
        if let receipt = receipts.latest(for: .journal), canUndo(receipt) == false {
            receipts.remove(receipt.id)
        }
    }

    private func canUndo(_ receipt: DurableReceipt) -> Bool {
        guard let token = receipt.decodeToken(JournalUndoToken.self) else { return false }
        switch token.change {
        case .savedEntry:
            guard let block = journalDay(id: token.dayID)?.blocks.first(where: { $0.id == token.blockID }) else {
                return false
            }
            return block.updatedAt <= receipt.appliedAt
        case .deletedEntry, .deletedDay:
            // Writing on that date since is fine: `restore` joins the two.
            return trash.item(token.trashID) != nil
        case .addedMedia:
            // Undo moves these to Recently deleted, so a transcript corrected
            // since is not lost either.
            let added = Set(token.addedBlockIDs ?? [])
            return journalDay(id: token.dayID)?.blocks.contains { added.contains($0.id) } == true
        }
    }

    private func takeBack(_ receipt: DurableReceipt) async -> Bool {
        guard let token = receipt.decodeToken(JournalUndoToken.self) else { return false }
        switch token.change {
        case .savedEntry:
            guard let blockID = token.blockID else { return false }
            return await undoText(JournalTextEntry(
                dayID: token.dayID, blockID: blockID,
                createdDay: token.createdDay, isPastDay: token.isPastDay == true
            ))
        case .deletedEntry, .deletedDay:
            guard let item = trash.item(token.trashID) else { return false }
            return await restore(item)
        case .addedMedia:
            return await takeBackMedia(token)
        }
    }

    private func takeBackMedia(_ token: JournalUndoToken) async -> Bool {
        for blockID in token.addedBlockIDs ?? [] {
            guard journalDay(id: token.dayID)?.blocks.contains(where: { $0.id == blockID }) == true else { continue }
            guard await trashEntry(dayID: token.dayID, blockID: blockID) != nil else { return false }
        }
        if token.createdDay, let day = journalDay(id: token.dayID), day.isBlankRecord {
            return await delete(day)
        }
        return true
    }
}
