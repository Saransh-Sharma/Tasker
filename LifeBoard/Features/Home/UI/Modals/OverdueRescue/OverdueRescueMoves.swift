import Foundation

/// Keep and Move later, through the one way a task moves: the plan, the
/// deadline and the time blocks change together, on one receipt.
extension OverdueRescueViewModel {
    func applyMove(
        task: TaskDefinition,
        to date: Date,
        using moves: MoveTaskUseCase,
        action: OverdueRescueDecisionAction,
        source: OverdueRescueDecisionSource,
        message: @escaping @MainActor (MoveResult) -> String
    ) {
        guard state == .active, isDecisionInFlight == false else { return }
        isDecisionInFlight = true
        let destination = MoveDestination.day(localDay(date))
        let now = nowProvider()
        Task { @MainActor [weak self] in
            do {
                let result = try await moves.move(taskIDs: [task.id], to: destination, settlesInPlace: true, now: now)
                self?.completeUpdate(
                    task: task,
                    action: action,
                    source: source,
                    message: message(result),
                    previousPlanningMetadata: nil,
                    moveReceiptID: result.receiptID
                )
            } catch {
                self?.isDecisionInFlight = false
                self?.errorMessage = error.localizedDescription
                _ = self?.transition(to: .error)
            }
        }
    }

    func undoMove(_ record: OverdueRescueUndoRecord, receiptID: UUID) {
        guard let moves else {
            errorMessage = String(localized: "Couldn’t undo the change.")
            return
        }
        Task { @MainActor [weak self] in
            do {
                try await moves.undo(MoveResult(receiptID: receiptID, receiptText: nil, taskIDs: [record.taskID]))
                self?.completeTaskUndo(record)
            } catch {
                self?.errorMessage = error.localizedDescription
            }
        }
    }

    /// A deadline still ahead stays; one that has arrived goes to the new day.
    func keptDeadline(of task: TaskDefinition, movingTo date: Date?) -> Date? {
        guard let date else { return task.dueDate }
        return TaskScheduleNormalizer.deadline(task.dueDate, afterMovingTo: date, now: nowProvider())
    }

    /// The deck decides in the plan's own time zone; the move speaks of days
    /// here. The day is what counts, so it is carried over by name.
    func localDay(_ date: Date) -> Date {
        let parts = launchContext.decisionCalendar().dateComponents([.year, .month, .day], from: date)
        return Calendar.current.date(from: parts) ?? date
    }
}
