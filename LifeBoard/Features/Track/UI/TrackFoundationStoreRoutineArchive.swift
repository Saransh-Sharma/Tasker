import Foundation

extension TrackFoundationStore {
    /// Archiving keeps the routine, its steps, its schedule and its runs. It is
    /// reversible, so it runs at once and offers Undo.
    @discardableResult
    func archiveRoutine(_ routine: RoutineDefinition) async -> Bool {
        guard await setRoutine(routine, archived: true) else {
            errorMessage = String(localized: "Couldn’t archive routine. Try again.")
            return false
        }
        routineArchive.offer(routine, message: String(localized: "Routine archived"))
        return true
    }

    @discardableResult
    func restoreRoutine(_ routine: RoutineDefinition) async -> Bool {
        guard await setRoutine(routine, archived: false) else {
            errorMessage = String(localized: "Couldn’t restore routine. Try again.")
            return false
        }
        routineArchive.offer(routine, message: String(localized: "Routine restored"))
        return true
    }

    /// Puts the routine back where the receipt found it. Only the archived flag
    /// changes, so an edit made since then is kept.
    func undoRoutineArchive() async {
        guard let receipt = routineArchive.takeUndo(),
              let current = (routines + archivedRoutines).first(where: { $0.id == receipt.original.id })
        else { return }
        guard await setRoutine(current, archived: receipt.original.isArchived) else {
            routineArchive.offerAgain(receipt)
            errorMessage = String(localized: "Couldn’t undo. Try again.")
            return
        }
    }

    private func setRoutine(_ routine: RoutineDefinition, archived: Bool) async -> Bool {
        var value = routine
        value.isArchived = archived
        value.updatedAt = Date()
        do {
            try await repository.saveRoutine(value)
        } catch {
            Haptic.fail.play()
            return false
        }
        Haptic.commit.play()
        await load()
        SystemSurfaceRefresher.requestRefreshSoon()
        return true
    }
}
