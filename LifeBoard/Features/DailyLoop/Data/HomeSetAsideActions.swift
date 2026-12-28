import Foundation

extension HomeLifeOSProjectionStore {
    /// Moves tasks to Someday in one change, so one Undo brings all of them
    /// back exactly as they were.
    func setAside(_ tasks: [PlanningTaskSummary]) async -> Bool {
        guard let planningRepository, tasks.isEmpty == false else { return false }
        let changes = tasks.map { task -> PlanMutation in
            var after = task.metadata
            after.unscheduledDisposition = .someday
            after.planningDay = nil
            after.updatedAt = Date()
            return .saveTaskMetadata(before: task.metadata, after: after)
        }
        do {
            let receipt = try await planningRepository.prepare(
                PlanMutation.batch(changes), source: "home.welcomeBack", summary: "Set aside \(tasks.count) tasks")
            try await planningRepository.apply(receiptID: receipt.id)
            setAsideReceiptID = receipt.id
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
