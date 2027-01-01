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
        guard var day = journalDay(id: entry.dayID),
              let index = day.blocks.firstIndex(where: { $0.id == entry.blockID }) else {
            reportProblem(String(localized: "Couldn’t find this check-in."))
            return false
        }
        let now = Date()
        day.blocks[index].energy = energy
        day.blocks[index].text = JournalMoodReasons.encode(reasons)
        day.blocks[index].updatedAt = now
        day.updatedAt = now
        do {
            try await repository.saveJournalMood(checkIn(energy: energy), day: day)
            await refreshAfterWriting(day)
            return true
        } catch {
            reportProblem(String(localized: "Couldn’t save check-in.")) { [weak self] in
                await self?.updateMood(entry, energy: energy, reasons: reasons)
            }
            return false
        }
    }

    /// Today's record may not be in `allDays` yet on the first save of the day.
    func journalDay(id: UUID) -> JournalDayValue? {
        today?.id == id ? today : allDays.first(where: { $0.id == id })
    }
}
