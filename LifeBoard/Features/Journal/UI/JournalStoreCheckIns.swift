import Foundation
import LifeBoardDomain
import LifeBoardPersistence

extension JournalStore.MoodEntry: Identifiable {
    var id: UUID { blockID }
}

extension JournalStore {
    /// "What’s behind it?" for a mood already saved: writes the energy and the
    /// reasons onto the same block and the same check-in, never a second one.
    @discardableResult
    func updateMood(_ entry: MoodEntry, energy: Int?, reasons: [String]) async -> Bool {
        guard let before = journalDay(id: entry.dayID)?.blocks.first(where: { $0.id == entry.blockID }),
              let mood = before.mood, let representativeDay = journalDay(id: entry.dayID)?.day else {
            reportProblem(String(localized: "Couldn’t find this check-in."))
            return false
        }
        func checkIn(energy: Int?) -> MoodEnergyCheckInValue {
            MoodEnergyCheckInValue(
                id: entry.checkInID, mood: mood, energy: energy, createdAt: before.createdAt,
                representativeDay: representativeDay, isRepresentative: true
            )
        }
        do {
            try await repository.saveMoodCheckIn(checkIn(energy: energy))
        } catch {
            reportProblem(String(localized: "Couldn’t save check-in.")) { [weak self] in
                await self?.updateMood(entry, energy: energy, reasons: reasons)
            }
            return false
        }
        // Read again: something else may have been written during the save.
        guard var day = journalDay(id: entry.dayID),
              let index = day.blocks.firstIndex(where: { $0.id == entry.blockID }) else {
            // The check-in was removed meanwhile, so it must not come back.
            try? await repository.deleteMoodCheckIn(id: entry.checkInID)
            reportProblem(String(localized: "Couldn’t find this check-in."))
            return false
        }
        let now = Date()
        day.blocks[index].energy = energy
        day.blocks[index].text = JournalMoodReasons.encode(reasons)
        day.blocks[index].updatedAt = now
        day.updatedAt = now
        guard await save(day) else {
            try? await repository.saveMoodCheckIn(checkIn(energy: before.energy))
            return false
        }
        return true
    }

    /// Photos for the day whose menu asked; `nil` or today is the usual path.
    func addPhotos(_ payloads: [Data], to dayID: UUID?) async {
        guard let dayID, dayID != today?.id else {
            await appendPhotos(payloads)
            return
        }
        guard payloads.isEmpty == false else { return }
        guard var day = journalDay(id: dayID) else {
            reportProblem(String(localized: "Couldn’t find this day."))
            return
        }
        for payload in payloads {
            let media = JournalMediaValue(dayID: day.id, kind: .photo, payload: payload, syncPolicy: .privateCloud)
            day.media.append(media)
            day.blocks.append(.init(dayID: day.id, kind: .photo, mediaID: media.id, ordinal: day.blocks.count))
        }
        day.updatedAt = Date()
        await save(day)
    }

    func addAudio(relativePath: String, duration: TimeInterval, transcription: String?, to dayID: UUID?) async -> Bool {
        guard let dayID, dayID != today?.id else {
            return await appendAudio(relativePath: relativePath, duration: duration, transcription: transcription)
        }
        guard var day = journalDay(id: dayID) else { return false }
        let media = JournalMediaValue(
            dayID: day.id, kind: .audio, relativePath: relativePath, duration: duration, syncPolicy: .protectedLocalOnly
        )
        day.media.append(media)
        day.blocks.append(.init(dayID: day.id, kind: .audio, text: transcription, mediaID: media.id, ordinal: day.blocks.count))
        day.updatedAt = Date()
        return await save(day)
    }

    /// Today's record may not be in `allDays` yet on the first save of the day.
    private func journalDay(id: UUID) -> JournalDayValue? {
        today?.id == id ? today : allDays.first(where: { $0.id == id })
    }
}
