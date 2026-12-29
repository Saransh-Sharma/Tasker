import Foundation
import LifeBoardContracts
import LifeBoardDomain
import LifeBoardPersistence
import LifeBoardUI

/// A journal receipt, the one thing its Undo does, and the recordings that
/// stay on disk for as long as that Undo is on offer.
struct JournalReceipt {
    let presentation: ActionReceiptPresentation
    let heldAudio: Set<String>
    let undo: @MainActor () async -> Bool

    init(message: String, heldAudio: Set<String> = [], undo: @escaping @MainActor () async -> Bool) {
        presentation = ActionReceiptPresentation(message: message)
        self.heldAudio = heldAudio
        self.undo = undo
    }
}

/// What a saved text entry wrote, so its receipt can take it back.
struct JournalTextEntry: Equatable {
    let dayID: UUID
    let blockID: UUID
    /// The entry started the day's record, so undoing it leaves no empty day.
    let createdDay: Bool
}

/// A removed entry and where it was.
struct JournalBlockDeletion: Equatable {
    let block: JournalBlockValue
    let media: JournalMediaValue?
    let index: Int

    var heldAudio: Set<String> {
        guard let media, media.kind == .audio, let path = media.relativePath else { return [] }
        return [path]
    }
}

/// Recordings whose entry was deleted but can still come back.
///
/// Process-wide rather than per store: the composer's voice note has its own
/// `JournalStore`, and its `load()` sweeps the same audio folder. In memory
/// only, so after a relaunch the first `load()` sweeps whatever was left.
@MainActor
enum JournalHeldAudio {
    private(set) static var paths: Set<String> = []

    static func hold(_ newPaths: Set<String>) {
        paths.formUnion(newPaths)
    }

    static func purge(_ ended: Set<String>) {
        for path in ended.intersection(paths) {
            paths.remove(path)
            try? JournalAudioFiles.delete(relativePath: path)
        }
    }
}

extension JournalDayValue {
    var audioRelativePaths: Set<String> {
        Set(media.compactMap { $0.kind == .audio ? $0.relativePath : nil })
    }
}

extension JournalStore {
    // MARK: Actions with a receipt

    /// Saves the entry and presents "Entry saved". The composer plays the
    /// haptic and shows a failed save itself.
    func saveEntry(
        _ text: String,
        promptID: String?,
        present: @escaping @MainActor (JournalReceipt) -> Void
    ) async -> Bool {
        guard let entry = await appendText(text, promptID: promptID) else { return false }
        present(JournalReceipt(message: ReceiptCopy.journalEntrySaved) {
            await self.undoText(entry)
        })
        return true
    }

    func deleteEntry(
        dayID: UUID,
        blockID: UUID,
        present: @escaping @MainActor (JournalReceipt) -> Void
    ) async {
        guard let removed = await deleteBlock(dayID: dayID, blockID: blockID) else {
            Haptic.fail.play()
            // "Try again" on the alert ends in the same receipt.
            if errorMessage != nil {
                errorRetry = { [weak self] in
                    await self?.deleteEntry(dayID: dayID, blockID: blockID, present: present)
                }
            }
            return
        }
        Haptic.commit.play()
        present(JournalReceipt(message: ReceiptCopy.journalEntryDeleted, heldAudio: removed.heldAudio) {
            await self.restoreBlock(removed)
        })
    }

    func deleteDay(
        _ day: JournalDayValue,
        present: @escaping @MainActor (JournalReceipt) -> Void
    ) async {
        guard let removed = await delete(currentDay(id: day.id) ?? day) else {
            Haptic.fail.play()
            errorRetry = { [weak self] in await self?.deleteDay(day, present: present) }
            return
        }
        Haptic.commit.play()
        present(JournalReceipt(message: ReceiptCopy.journalDayDeleted, heldAudio: removed.audioRelativePaths) {
            await self.restoreDay(removed)
        })
    }

    // MARK: Deletes and their undo

    /// Removes one entry and returns it for `restoreBlock`. A recording stays
    /// on disk until `purgeHeldAudio`.
    @discardableResult
    func deleteBlock(dayID: UUID, blockID: UUID) async -> JournalBlockDeletion? {
        guard var day = currentDay(id: dayID),
              let index = day.blocks.firstIndex(where: { $0.id == blockID }) else { return nil }
        let block = day.blocks.remove(at: index)
        let media = block.mediaID.flatMap { id in day.media.first(where: { $0.id == id }) }
        if let media { day.media.removeAll { $0.id == media.id } }
        let removed = JournalBlockDeletion(block: block, media: media, index: index)
        renumber(&day)
        JournalHeldAudio.hold(removed.heldAudio)
        return await save(day) ? removed : nil
    }

    /// Puts the entry back into the day as it is now, so anything written
    /// since the delete stays.
    @discardableResult
    func restoreBlock(_ removed: JournalBlockDeletion) async -> Bool {
        guard var day = currentDay(id: removed.block.dayID) else {
            reportProblem(String(localized: "Couldn’t restore this entry."))
            return false
        }
        guard day.blocks.contains(where: { $0.id == removed.block.id }) == false else { return true }
        if let media = removed.media, day.media.contains(where: { $0.id == media.id }) == false {
            day.media.append(media)
        }
        day.blocks.insert(removed.block, at: min(removed.index, day.blocks.count))
        renumber(&day)
        return await save(day)
    }

    /// Puts the day back. A date has one record, so when something was written
    /// on it since the delete, the removed entries join that record instead.
    @discardableResult
    func restoreDay(_ removed: JournalDayValue) async -> Bool {
        let current: JournalDayValue?
        do {
            current = try await repository.fetchJournalDay(containing: removed.day)
        } catch {
            reportProblem(String(localized: "Couldn’t restore this day.")) { [weak self] in
                await self?.restoreDay(removed)
            }
            return false
        }
        guard var day = current else { return await save(removed) }

        let blockIDs = Set(day.blocks.map(\.id))
        let mediaIDs = Set(day.media.map(\.id))
        let blocks = removed.blocks.filter { blockIDs.contains($0.id) == false }.map { block in
            var copy = block
            copy.dayID = day.id
            return copy
        }
        let media = removed.media.filter { mediaIDs.contains($0.id) == false }.map { item in
            var copy = item
            copy.dayID = day.id
            return copy
        }
        day.blocks = blocks + day.blocks
        day.media = media + day.media
        day.summary = day.summary ?? removed.summary
        day.isStarred = day.isStarred || removed.isStarred
        day.representativeCheckInID = day.representativeCheckInID ?? removed.representativeCheckInID
        // The stricter choice wins: words hidden from Eva stay hidden.
        if day.aiExclusion == .included || removed.aiExclusion == .excludedFromAIAndReflection {
            day.aiExclusion = removed.aiExclusion
        }
        renumber(&day)
        return await save(day)
    }

    /// Undo for a saved entry: its words go back to the draft, then the entry
    /// goes. In that order, so a failure never loses the words.
    @discardableResult
    func undoText(_ entry: JournalTextEntry) async -> Bool {
        guard let block = currentDay(id: entry.dayID)?.blocks.first(where: { $0.id == entry.blockID }) else {
            reportProblem(String(localized: "Couldn’t find this entry."))
            return false
        }
        // A draft started since the save is kept under the restored words.
        let words = [block.text, draft?.text].compactMap { $0 }.filter { $0.isEmpty == false }.joined(separator: "\n\n")
        let promptID = block.promptID == JournalEntryGrouping.breakMarker ? nil : block.promptID
        await saveDraftText(words, promptID: promptID)
        guard draft?.text == words, var day = currentDay(id: entry.dayID) else { return false }

        day.blocks.removeAll { $0.id == entry.blockID }
        renumber(&day)
        let leavesNothing = day.blocks.isEmpty && day.media.isEmpty
            && (day.summary ?? "").isEmpty && day.isStarred == false
        if entry.createdDay, leavesNothing { return await delete(day) != nil }
        return await save(day)
    }

    /// Deletes recordings once their receipt, and so their Undo, is over.
    /// Anything a stored day still plays is left alone.
    func purgeHeldAudio(_ paths: Set<String>) {
        guard paths.isEmpty == false else { return }
        let stored = allDays.reduce(into: Set<String>()) { $0.formUnion($1.audioRelativePaths) }
        JournalHeldAudio.purge(paths.subtracting(stored))
    }

    // MARK: Helpers

    /// Today's record may not be in `allDays` yet on the first save of the day.
    private func currentDay(id: UUID) -> JournalDayValue? {
        today?.id == id ? today : allDays.first(where: { $0.id == id })
    }

    private func renumber(_ day: inout JournalDayValue) {
        for index in day.blocks.indices { day.blocks[index].ordinal = index }
        day.updatedAt = Date()
    }
}
