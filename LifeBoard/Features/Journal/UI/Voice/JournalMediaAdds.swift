import Foundation
import LifeBoardDomain
import LifeBoardPersistence

extension JournalStore {
    /// Photos for the day whose menu asked; `nil` is today.
    func addPhotos(_ payloads: [Data], to dayID: UUID?, date: Date = Date(), receipts: DurableReceiptStore) async {
        guard payloads.isEmpty == false else { return }
        guard var day = mediaDay(dayID, date: date) else {
            reportProblem(String(localized: "Couldn’t find this day."))
            return
        }
        let createdDay = journalDay(id: day.id) == nil
        var added: [UUID] = []
        for payload in payloads {
            let media = JournalMediaValue(dayID: day.id, kind: .photo, payload: payload, syncPolicy: .privateCloud)
            let block = JournalBlockValue(dayID: day.id, kind: .photo, mediaID: media.id, ordinal: day.blocks.count)
            day.media.append(media)
            day.blocks.append(block)
            added.append(block.id)
        }
        day.updatedAt = Date()
        guard await save(day) else {
            errorRetry = { [weak self] in await self?.addPhotos(payloads, to: dayID, date: date, receipts: receipts) }
            return
        }
        Haptic.commit.play()
        let action = leaveReceipt(
            added.count == 1 ? String(localized: "Photo added") : String(localized: "\(added.count) photos added"),
            token: JournalUndoToken(change: .addedMedia, dayID: day.id, createdDay: createdDay, addedBlockIDs: added),
            in: receipts
        )
        if payloads.contains(where: { !$0.isEmpty }) { RetentionPilot.shared.saved(.journal, token: action) }
    }

    /// A recording is an entry of its own, or joins `entryID`. Its transcript
    /// goes on the same block (`updateAudioTranscription`), and only there.
    func addRecording(
        relativePath: String,
        duration: TimeInterval,
        joining entryID: UUID? = nil,
        to dayID: UUID?,
        date: Date = Date(),
        receipts: DurableReceiptStore
    ) async -> Bool {
        guard var day = mediaDay(dayID, date: date) else { return false }
        let createdDay = journalDay(id: day.id) == nil
        let media = JournalMediaValue(
            dayID: day.id, kind: .audio, relativePath: relativePath, duration: duration, syncPolicy: .protectedLocalOnly
        )
        var block = JournalBlockValue(
            dayID: day.id, kind: .audio, mediaID: media.id,
            promptID: day.blocks.isEmpty ? nil : JournalEntryGrouping.breakMarker
        )
        var index = day.blocks.count
        var joins = false
        if let entryID,
           let entry = JournalEntryGrouping.entries(for: day.blocks).first(where: { $0.id == entryID }),
           let last = day.blocks.firstIndex(where: { $0.id == entry.blocks.last?.id }) {
            block.promptID = JournalEntryGrouping.joinMarker
            index = last + 1
            joins = true
        }
        day.media.append(media)
        day.blocks.insert(block, at: index)
        day.renumber()
        guard await save(day) else {
            // The composer says it and offers the retry.
            errorMessage = nil
            errorRetry = nil
            return false
        }
        let action = leaveReceipt(
            joins ? String(localized: "Recording added to entry") : String(localized: "Recording saved"),
            token: JournalUndoToken(change: .addedMedia, dayID: day.id, createdDay: createdDay, addedBlockIDs: [block.id]),
            in: receipts
        )
        if duration.isFinite, duration > 0, !relativePath.isEmpty {
            RetentionPilot.shared.saved(.journal, token: action)
        }
        return true
    }

    /// The entry "Add to entry" adds to: the day's latest, unless all it holds
    /// is a mood.
    func entryToJoin(on dayID: UUID?, date: Date = Date()) -> JournalEntryGroup? {
        guard let day = mediaDay(dayID, date: date) else { return nil }
        return JournalEntryGrouping.entries(for: day.blocks).last { entry in
            entry.blocks.contains { $0.kind != .mood && $0.kind != .dayClose }
        }
    }

    /// Today may have no record yet.
    private func mediaDay(_ dayID: UUID?, date: Date) -> JournalDayValue? {
        if let dayID { return journalDay(id: dayID) }
        let calendar = Calendar.current
        guard JournalWritableDay.contains(date) else { return nil }
        if let today, calendar.isDate(today.day, inSameDayAs: date) { return today }
        return allDays.first { calendar.isDate($0.day, inSameDayAs: date) }
            ?? JournalDayValue(day: date)
    }
}
