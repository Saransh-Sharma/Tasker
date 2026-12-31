import Foundation
import LifeBoardDomain
import Observation

/// A mood that was just logged, for its receipt.
struct MoodReceipt: Equatable, Identifiable {
    let id: UUID
    var checkIn: MoodEnergyCheckInValue

    /// "Tired · 9:12 PM", and the energy once one was added.
    @MainActor var presentation: ActionReceiptPresentation {
        ActionReceiptPresentation(
            id: id,
            message: MoodStore.fact(checkIn),
            detail: checkIn.energy.map { String(localized: "Energy \($0)/5") }
        )
    }
}

/// The one store for mood check-ins. Track logs a check-in here; Journal writes
/// the same check-in beside an entry of its own, and a change made here reaches
/// that entry too, so the two never disagree.
@MainActor
@Observable
final class MoodStore {
    /// The last 30 days, newest first.
    private(set) var checkIns: [MoodEnergyCheckInValue] = []
    private(set) var receipt: MoodReceipt?
    private(set) var isSaving = false
    /// The receipt is showing energy levels instead of the mood.
    var isAddingEnergy = false
    var errorMessage: String?

    private let repository: any PhaseIIRepository
    /// `ReceiptBar` closes before its Undo runs, so this outlives the receipt.
    @ObservationIgnored private var undoable: MoodEnergyCheckInValue?

    init(repository: any PhaseIIRepository) {
        self.repository = repository
    }

    static func fact(_ checkIn: MoodEnergyCheckInValue, now: Date = Date()) -> String {
        let time = TrackTodayRows.timeText(checkIn.createdAt, now: now, calendar: .current)
        return "\(checkIn.mood.displayName) · \(time)"
    }

    func load(now: Date = Date()) async {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        do {
            adopt(try await repository.fetchMoodCheckIns(
                from: calendar.date(byAdding: .day, value: -29, to: today),
                to: calendar.date(byAdding: .day, value: 1, to: today)
            ))
        } catch {
            errorMessage = String(localized: "Couldn’t load check-ins. Try again.")
        }
    }

    /// Takes what another store already read.
    func adopt(_ values: [MoodEnergyCheckInValue]) {
        let newest = values.sorted { $0.createdAt > $1.createdAt }
        if checkIns != newest { checkIns = newest }
    }

    /// One tap: the mood alone. Energy follows on the receipt.
    @discardableResult
    func log(_ mood: JournalMood) async -> Bool {
        guard isSaving == false else { return false }
        isSaving = true
        defer { isSaving = false }
        let checkIn = MoodEnergyCheckInValue(mood: mood, energy: nil)
        do {
            try await write(checkIn)
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t save check-in. Try again.")
            return false
        }
        Haptic.commit.play()
        undoable = checkIn
        isAddingEnergy = false
        receipt = MoodReceipt(id: UUID(), checkIn: checkIn)
        return true
    }

    /// Adds energy to the check-in the receipt is about, never a second one.
    func setEnergy(_ level: Int) async {
        guard isSaving == false, var checkIn = receipt?.checkIn else { return }
        isSaving = true
        defer { isSaving = false }
        checkIn.energy = min(5, max(1, level))
        do {
            try await write(checkIn)
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t save energy. Try again.")
            return
        }
        Haptic.commit.play()
        undoable = checkIn
        isAddingEnergy = false
        receipt = MoodReceipt(id: UUID(), checkIn: checkIn)
    }

    func undo() async {
        guard let checkIn = undoable else { return }
        undoable = nil
        clearReceipt()
        do {
            _ = try await remove(checkIn)
        } catch {
            Haptic.fail.play()
            undoable = checkIn
            receipt = MoodReceipt(id: UUID(), checkIn: checkIn)
            errorMessage = String(localized: "Couldn’t undo. Try again.")
        }
    }

    func clearReceipt() {
        receipt = nil
        isAddingEnergy = false
    }

    /// Saves a new or changed check-in, and the entry Journal keeps with it.
    func write(_ checkIn: MoodEnergyCheckInValue) async throws {
        try await repository.saveMoodCheckIn(checkIn)
        if let (day, index) = try await journalEntry(for: checkIn),
           day.blocks[index].mood != checkIn.mood || day.blocks[index].energy != checkIn.energy {
            var changed = day
            let now = Date()
            changed.blocks[index].mood = checkIn.mood
            changed.blocks[index].energy = checkIn.energy
            changed.blocks[index].updatedAt = now
            changed.updatedAt = now
            try await repository.saveJournalDay(changed)
        }
        adopt(checkIns.filter { $0.id != checkIn.id } + [checkIn])
    }

    /// Deletes a check-in with Journal's entry for it. The result puts both back.
    func remove(_ checkIn: MoodEnergyCheckInValue) async throws -> @MainActor () async throws -> Void {
        let entry = try await journalEntry(for: checkIn)
        try await repository.deleteMoodCheckIn(id: checkIn.id)
        adopt(checkIns.filter { $0.id != checkIn.id })
        guard let (day, index) = entry else {
            return { [self] in try await write(checkIn) }
        }
        var changed = day
        let block = changed.blocks.remove(at: index)
        for position in changed.blocks.indices { changed.blocks[position].ordinal = position }
        let wasRepresentative = changed.representativeCheckInID == checkIn.id
        if wasRepresentative { changed.representativeCheckInID = nil }
        changed.updatedAt = Date()
        do {
            try await repository.saveJournalDay(changed)
        } catch {
            try? await write(checkIn)
            throw error
        }
        return { [self] in
            // Read again: Journal may have changed the day since.
            if var current = try await repository.fetchJournalDay(containing: day.day),
               current.blocks.contains(where: { $0.id == block.id }) == false {
                current.blocks.insert(block, at: min(index, current.blocks.count))
                for position in current.blocks.indices { current.blocks[position].ordinal = position }
                if wasRepresentative, current.representativeCheckInID == nil {
                    current.representativeCheckInID = checkIn.id
                }
                current.updatedAt = Date()
                try await repository.saveJournalDay(current)
            }
            try await write(checkIn)
        }
    }

    /// Journal stamps a check-in with its day and gives both records one time.
    /// Track's own check-ins have no day, so they have no entry.
    private func journalEntry(
        for checkIn: MoodEnergyCheckInValue
    ) async throws -> (day: JournalDayValue, index: Int)? {
        guard let date = checkIn.representativeDay,
              let day = try await repository.fetchJournalDay(containing: date),
              let index = day.blocks.firstIndex(where: {
                  $0.kind == .mood && abs($0.createdAt.timeIntervalSince(checkIn.createdAt)) < 0.5
              }) else { return nil }
        return (day, index)
    }
}
