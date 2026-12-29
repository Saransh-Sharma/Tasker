import Foundation

extension HomeLifeOSProjectionStore {
    /// Moves tasks to Someday in one change, so one Undo brings all of them
    /// back exactly as they were. A deadline that has arrived is cleared; it
    /// would keep asking.
    func setAside(_ tasks: [PlanningTaskSummary]) async -> Bool {
        guard let planningRepository, tasks.isEmpty == false else { return false }
        do {
            let result = try await planningRepository.moveTasks.move(taskIDs: tasks.map(\.id), to: .someday)
            setAsideReceiptID = result.receiptID
            mutationRevision &+= 1
            await refreshCommittedTaskAgenda(required: planningRepository.sourceRevisions.snapshot())
            return true
        } catch {
            taskMutationError = String(localized: "Couldn’t set tasks aside. Try again.")
            return false
        }
    }

    func undoSetAside() async -> Bool {
        guard let planningRepository, let receiptID = setAsideReceiptID else { return false }
        do {
            try await planningRepository.undo(receiptID: receiptID)
            setAsideReceiptID = nil
            mutationRevision &+= 1
            await refreshCommittedTaskAgenda(required: planningRepository.sourceRevisions.snapshot())
            return true
        } catch {
            taskMutationError = String(localized: "Couldn’t undo. The tasks are still in Someday.")
            return false
        }
    }
}
