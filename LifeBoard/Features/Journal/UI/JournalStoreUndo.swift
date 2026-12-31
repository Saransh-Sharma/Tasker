import Foundation
import LifeBoardContracts
import LifeBoardDomain
import LifeBoardPersistence
import LifeBoardUI

/// A receipt for a change with no durable twin (mood, title), and the one
/// thing its Undo does.
struct JournalReceipt {
    let presentation: ActionReceiptPresentation
    let undo: @MainActor () async -> Bool

    init(message: String, undo: @escaping @MainActor () async -> Bool) {
        presentation = ActionReceiptPresentation(message: message)
        self.undo = undo
    }
}

/// What a saved text entry wrote, so its receipt can take it back.
struct JournalTextEntry: Equatable {
    let dayID: UUID
    let blockID: UUID
    /// The entry started the day's record, so undoing it leaves no empty day.
    let createdDay: Bool
    /// Written for an earlier day, so its words go back to that day's draft.
    var isPastDay = false
}

extension JournalDayValue {
    var audioRelativePaths: Set<String> {
        Set(media.compactMap { $0.kind == .audio ? $0.relativePath : nil })
    }

    /// Nothing a person would miss.
    var isBlankRecord: Bool {
        blocks.isEmpty && media.isEmpty && (summary ?? "").isEmpty && isStarred == false
    }

    mutating func renumber(at now: Date = Date()) {
        for index in blocks.indices { blocks[index].ordinal = index }
        updatedAt = now
    }

    /// This day with a removed day, or a removed entry (`index`), put back.
    /// What is here now always wins, so nothing written since is lost.
    func joined(with removed: JournalDayValue, at index: Int? = nil) -> JournalDayValue {
        var day = self
        let blockIDs = Set(blocks.map(\.id))
        let mediaIDs = Set(media.map(\.id))
        let returningBlocks = removed.blocks.filter { blockIDs.contains($0.id) == false }.map { block in
            var copy = block
            copy.dayID = id
            return copy
        }
        // Media whose entry is still here belongs to that newer entry.
        let returningMediaIDs = Set(returningBlocks.compactMap(\.mediaID))
        let returningMedia = removed.media
            .filter { mediaIDs.contains($0.id) == false && returningMediaIDs.contains($0.id) }
            .map { item in
                var copy = item
                copy.dayID = id
                return copy
            }
        day.blocks.insert(contentsOf: returningBlocks, at: min(index ?? 0, day.blocks.count))
        day.media = returningMedia + day.media
        day.summary = day.summary ?? removed.summary
        day.isStarred = day.isStarred || removed.isStarred
        day.representativeCheckInID = day.representativeCheckInID ?? removed.representativeCheckInID
        // The stricter choice wins: words hidden from Eva stay hidden.
        if day.aiExclusion == .included || removed.aiExclusion == .excludedFromAIAndReflection {
            day.aiExclusion = removed.aiExclusion
        }
        day.renumber()
        return day
    }
}

extension JournalStore {
    // MARK: Into Recently deleted

    /// Keeps the day in Recently deleted, then removes it. In that order, so a
    /// failure at any point never loses it.
    func trashDay(_ day: JournalDayValue) async -> JournalTrashItem? {
        let latest = journalDay(id: day.id) ?? day
        guard let item = trash.keep(latest) else {
            reportProblem(String(localized: "Couldn’t delete this day."))
            return nil
        }
        guard await delete(latest) else {
            trash.remove(item.id)
            return nil
        }
        trash.takeRecordings(of: item)
        return item
    }

    func trashEntry(dayID: UUID, blockID: UUID) async -> JournalTrashItem? {
        guard var day = journalDay(id: dayID),
              let index = day.blocks.firstIndex(where: { $0.id == blockID }) else { return nil }
        let block = day.blocks.remove(at: index)
        let media = day.media.filter { $0.id == block.mediaID }
        day.media.removeAll { $0.id == block.mediaID }
        day.renumber()

        let removed = JournalDayValue(
            id: day.id, day: day.day, createdAt: day.createdAt,
            blocks: [block], media: media, aiExclusion: day.aiExclusion
        )
        guard let item = trash.keep(removed, entryIndex: index) else {
            reportProblem(String(localized: "Couldn’t delete this entry."))
            return nil
        }
        guard await save(day) else {
            trash.remove(item.id)
            return nil
        }
        trash.takeRecordings(of: item)
        return item
    }

    // MARK: Out of Recently deleted

    /// Puts a day or an entry back. A date has one record, so when something
    /// is there now, the removed entries join it.
    @discardableResult
    func restore(_ item: JournalTrashItem, requiresUnlock: Bool = false) async -> Bool {
        guard (!requiresUnlock || trash.isUnlocked), trash.beginRestore(item.id) else { return false }
        defer { trash.finishRestore(item.id) }
        let problem = item.isEntry
            ? String(localized: "Couldn’t restore this entry.")
            : String(localized: "Couldn’t restore this day.")
        guard let removed = trash.contents(of: item) else {
            reportProblem(problem)
            return false
        }
        let restored: JournalDayValue
        do {
            // Keep-both imports can give one calendar day several identities.
            // Prefer the actual source record, even when it is the older copy.
            let days = try await repository.fetchJournalDays(search: nil, starredOnly: false, mood: nil)
            let current = days.first { $0.id == removed.id }
                ?? days.first { Calendar.current.isDate($0.day, inSameDayAs: removed.day) }
            guard !Task.isCancelled, !requiresUnlock || trash.isUnlocked else { return false }
            if let current, !removed.blocks.isEmpty,
               Set(removed.blocks.map(\.id)).isSubset(of: Set(current.blocks.map(\.id))),
               Set(removed.media.map(\.id)).isSubset(of: Set(current.media.map(\.id))) {
                // Save reached disk before termination. Never write the stale
                // block over the latest edit or move its audio away again.
                guard trash.returnRecordings(of: item), trash.remove(item.id) else {
                    reportProblem(problem) { [weak self] in await self?.restore(item, requiresUnlock: requiresUnlock) }
                    return false
                }
                return true
            }
            restored = current?.joined(with: removed, at: item.entryIndex) ?? removed
        } catch {
            reportProblem(problem) { [weak self] in await self?.restore(item, requiresUnlock: requiresUnlock) }
            return false
        }
        // An unsuccessful restore leaves the manifest in place. The next
        // sweep adopts only clips absent from every committed day.
        guard trash.returnRecordings(of: item), await save(restored), trash.remove(item.id) else {
            reportProblem(problem) { [weak self] in await self?.restore(item, requiresUnlock: requiresUnlock) }
            return false
        }
        return true
    }

    /// Restore from Recently deleted, which needs the journal open. Undo on a
    /// receipt uses `restore`: it is on the journal's own screen.
    func restoreFromList(_ item: JournalTrashItem) async -> Bool {
        guard trash.isUnlocked else { return false }
        return await restore(item, requiresUnlock: true)
    }

    /// After `load()`: ends what is past its thirty days, and finishes a
    /// delete that was cut off before its recordings moved.
    func settleTrash() {
        trash.purgeExpired()
        // A journal that could not be read proves nothing about its recordings.
        guard errorMessage == nil else { return }
        let stored = allDays.reduce(into: Set<String>()) { $0.formUnion($1.audioRelativePaths) }
        trash.adoptRecordings(excluding: stored)
    }

    // MARK: Undo for a saved entry

    /// The words go back to the draft, then the entry goes. In that order, so
    /// a failure never loses the words.
    @discardableResult
    func undoText(_ entry: JournalTextEntry) async -> Bool {
        guard var day = journalDay(id: entry.dayID),
              let block = day.blocks.first(where: { $0.id == entry.blockID }) else {
            reportProblem(String(localized: "Couldn’t find this entry."))
            return false
        }
        let date = day.day
        // A draft started since the save is kept under the restored words.
        let waiting = entry.isPastDay ? dayDrafts.text(for: date) : draft?.text
        let words = [block.text, waiting].compactMap { $0 }.filter { $0.isEmpty == false }.joined(separator: "\n\n")
        if entry.isPastDay {
            guard dayDrafts.save(words, for: date) else {
                reportProblem(String(localized: "Couldn’t undo. Your entry is kept."))
                return false
            }
        } else {
            let promptID = block.promptID == JournalEntryGrouping.breakMarker ? nil : block.promptID
            await saveDraftText(words, promptID: promptID)
            guard draft?.text == words, let latest = journalDay(id: entry.dayID) else { return false }
            day = latest
        }

        day.blocks.removeAll { $0.id == entry.blockID }
        day.renumber()
        if entry.createdDay, day.isBlankRecord { return await delete(day) }
        return await save(day)
    }
}
