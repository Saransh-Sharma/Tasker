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
            taskMutationError = String(localized: "Couldn’t move tasks. Try again.")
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

struct HomeReviewedMoveToken: Codable {
    let action: HomeTaskReview
    let taskID: UUID
}

extension HomeLifeOSProjectionStore {
    func reviewChoices(_ action: HomeTaskReview) async throws -> [PlanningTaskSummary] {
        guard let planningRepository else { throw HomeTaskReviewError.changed }
        let tasks = try await planningRepository.fetchOpenPlanningTasks()
        return action.eligible(tasks, now: presentationDate)
    }

    func moveReviewed(_ choice: PlanningTaskSummary, action: HomeTaskReview, shownOn date: Date) async throws {
        guard let planningRepository,
              try await reviewChoices(action).contains(choice),
              Calendar.current.isDate(date, inSameDayAs: presentationDate),
              action != .anytime || isNothingPlannedToday(hasFinishedTasks: false)
        else { throw HomeTaskReviewError.changed }
        let result = try await planningRepository.moveTasks.moveReviewed(choice, to: action, now: presentationDate)
        guard let id = result.receiptID, let text = result.receiptText else { throw HomeTaskReviewError.changed }
        let token = HomeReviewedMoveToken(action: action, taskID: choice.id)
        DurableReceiptStore.shared.add(.init(
            id: id, source: .home, message: text, undoToken: DurableReceipt.encodeToken(token)
        ))
        mutationRevision &+= 1
        await refreshCommittedTaskAgenda(required: planningRepository.sourceRevisions.snapshot())
    }

    /// A device receipt must also exist in this workspace's planning ledger.
    func ownsReviewedMove(_ receipt: DurableReceipt) async throws -> Bool {
        guard let token = receipt.decodeToken(HomeReviewedMoveToken.self), let planningRepository else { return false }
        let records = try await planningRepository.fetchMutationReceipts(since: receipt.appliedAt.addingTimeInterval(-60))
        return records.contains {
            $0.receipt.id == receipt.id && $0.receipt.source == token.action.rawValue && $0.state == .applied
        }
    }

    func undoReviewedMove(_ receipt: DurableReceipt) async throws {
        guard let planningRepository, let token = receipt.decodeToken(HomeReviewedMoveToken.self),
              DurableReceiptStore.shared.latest(for: .home)?.id == receipt.id,
              try await ownsReviewedMove(receipt) else { throw HomeTaskReviewError.changed }
        try await planningRepository.moveTasks.undo(.init(
            receiptID: receipt.id, receiptText: receipt.message, taskIDs: [token.taskID]
        ))
        DurableReceiptStore.shared.remove(receipt.id)
        mutationRevision &+= 1
        await refreshCommittedTaskAgenda(required: planningRepository.sourceRevisions.snapshot())
    }
}
