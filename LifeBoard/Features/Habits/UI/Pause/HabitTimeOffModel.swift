import LifeBoardDomain
import Observation
import SwiftUI

extension EnvironmentValues {
    /// Set in `sceneCapabilities`. Without it a habit can only be paused until
    /// it is resumed.
    @Entry var habitTimeOff: HabitTimeOffStore? = nil
}

/// The pause and the days off of one habit, or of all of them, on a screen.
@MainActor
@Observable
final class HabitTimeOffModel {
    let scope: HabitTimeOffScope
    private(set) var status = HabitTimeOffStatus()
    /// The last pause or resume, until it is undone or dismissed.
    var receipt: HabitPauseReceipt?
    /// Grows with every saved pause, resume and undo, so the screen reads the
    /// habit again.
    private(set) var changeCount = 0
    private(set) var errorMessage: String?

    @ObservationIgnored private var store: HabitTimeOffStore?
    /// Days are saved one change after another, in the order they were picked.
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var waitingSaves = 0

    init(scope: HabitTimeOffScope) { self.scope = scope }

    func load(from store: HabitTimeOffStore?) async {
        guard let store else { return }
        self.store = store
        guard waitingSaves == 0 else { return }
        do {
            let read = try await store.status(of: scope)
            // Days picked while this was read are newer.
            if waitingSaves == 0 { status = read }
        } catch {
            errorMessage = String(localized: "Couldn’t load days off.")
        }
    }

    /// The days picked in the calendar. Shown at once, saved behind.
    func setDaysOff(_ days: Set<PlanningDay>) {
        guard let store else { return }
        let old = status.daysOff
        let oldDates = Set(old.map(HabitCalendarDate.init)), newDates = Set(days.map(HabitCalendarDate.init))
        let added = days.filter { oldDates.contains(HabitCalendarDate($0)) == false }
        let removed = old.filter { newDates.contains(HabitCalendarDate($0)) == false }
        guard added.isEmpty == false || removed.isEmpty == false else { return }
        status.daysOff = days
        errorMessage = nil
        waitingSaves += 1
        let previous = saving
        let scope = scope
        saving = Task {
            await previous?.value
            var failed = false
            do {
                try await store.changeDaysOff(adding: added, removing: removed, for: scope)
            } catch {
                failed = true
                Haptic.fail.play()
            }
            waitingSaves -= 1
            await load(from: store)
            if failed { errorMessage = String(localized: "Couldn’t save days off.") }
        }
    }

    /// The sheet saved a pause.
    func didPause(_ receipt: HabitPauseReceipt) async {
        self.receipt = receipt
        errorMessage = nil
        await load(from: store)
        changeCount += 1
    }

    func resume() async -> Bool {
        await change { store, scope in try await store.resume(scope) }
    }

    func undo(_ receipt: HabitPauseReceipt) async -> Bool {
        let undone = await change { store, _ in
            try await store.undo(receipt)
            return nil
        }
        self.receipt = undone ? nil : HabitPauseReceipt(message: String(localized: "Couldn’t undo. Try again."), changes: receipt.changes)
        return undone
    }

    private func change(
        _ write: (HabitTimeOffStore, HabitTimeOffScope) async throws -> HabitPauseReceipt?
    ) async -> Bool {
        guard let store else { return false }
        do {
            receipt = try await write(store, scope)
            errorMessage = nil
        } catch {
            errorMessage = String(localized: "Couldn’t update pause.")
            return false
        }
        await load(from: store)
        changeCount += 1
        return true
    }
}
