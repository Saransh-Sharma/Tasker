import Foundation

extension PlanStore {
    /// Moves a task to a day the way the Move sheet does, so its deadline, time
    /// and blocks follow the one rule. Without a move use case it only changes
    /// the planned day.
    func move(_ task: PlanningTaskSummary, to day: PlanningDay) async {
        guard let moveTasks, let date = day.startDate(calendar: workspaceCalendar) else {
            await updateTask(task, planningDay: day)
            return
        }
        do {
            let result = try await moveTasks.move(taskIDs: [task.id], to: .day(date))
            guard result.receiptID != nil else { return }
            adoptMove(result)
            Haptic.commit.play()
            await load()
        } catch {
            Haptic.fail.play()
            errorMessage = error.localizedDescription
        }
    }

    /// Shows a move's receipt where Plan shows its own. Both live in the same
    /// ledger, so Undo is the same call.
    func adoptMove(_ result: MoveResult) {
        guard let id = result.receiptID, let text = result.receiptText else { return }
        let title = result.taskIDs.count == 1 ? result.taskIDs.first.flatMap { task(for: $0)?.title } : nil
        record(id, PlanReceipt.Copy(text, detail: title))
    }
}
