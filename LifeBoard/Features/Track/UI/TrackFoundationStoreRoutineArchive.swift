import Foundation
import Observation

/// The last routine archived or restored, for every routine screen.
///
/// Each screen has its own store, and archiving from a routine's page closes
/// that page. The receipt has to be there on the list behind it.
@MainActor
@Observable
final class RoutineArchiveReceipts {
    static let shared = RoutineArchiveReceipts()
    var slot = ArchiveReceiptSlot<RoutineDefinition>()
}

extension AppRouter {
    /// Closes a routine's page, unless the person already left it.
    func leaveRoutine(_ id: UUID) {
        guard path(for: .track).last == .routine(id) else { return }
        pop(in: .track)
    }
}

extension TrackFoundationStore {
    var routineArchive: ArchiveReceiptSlot<RoutineDefinition> {
        get { routineArchiveReceipts.slot }
        set { routineArchiveReceipts.slot = newValue }
    }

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
        guard let receipt = routineArchive.takeUndo() else { return }
        // The change may have been made on another screen, so read it fresh.
        await load()
        guard let current = (routines + archivedRoutines).first(where: { $0.id == receipt.original.id }) else { return }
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
