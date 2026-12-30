import Foundation
import LifeBoardDomain

extension PlanStore {
    /// Moves a task to a day the way the Move sheet does, so its deadline, time
    /// and blocks follow the one rule. Without a move use case it only changes
    /// the planned day.
    func move(_ task: PlanningTaskSummary, to day: PlanningDay, asShift: Bool = false) async {
        guard !isPlacingTask, weekMoveQuestion == nil, task.dependenciesReady else { return }
        isPlacingTask = true
        defer { isPlacingTask = false }
        guard let moveTasks, let date = day.startDate(calendar: workspaceCalendar) else {
            await updateTask(task, planningDay: day)
            return
        }
        do {
            guard let current = try await moveTasks.tasks(ids: [task.id]).first, !current.isComplete,
                  current.planning.planningDay == task.metadata.planningDay,
                  current.planning.unscheduledDisposition == task.metadata.unscheduledDisposition,
                  current.state.scheduledStartAt == task.scheduledStartAt,
                  current.state.dueDate == task.dueDate,
                  !current.isPlanned(on: date, calendar: workspaceCalendar) else { return }

            let result: MoveResult
            if ThirdMove.asks(moveCount: current.state.moveCount), let fitPlan {
                // A dated drop is already the answer to Pick a day. The arrows
                // only request a relative shift, so ask before changing anything.
                if asShift {
                    weekMoveQuestion = try await fitPlan.question(moving: task.id)
                    return
                }
                result = try await fitPlan.move(taskIDs: [task.id], to: .day(date), answers: [:])
            } else {
                result = try await moveTasks.move(taskIDs: [task.id], to: .day(date), matching: [task.id: current])
            }
            guard result.receiptID != nil else { return }
            adoptMove(result)
            Haptic.commit.play()
            await load()
        } catch {
            Haptic.fail.play()
            errorMessage = error.localizedDescription
        }
    }

    /// A suggestion must still fit its whole estimate. A drop takes up to
    /// the available time. Both create one block under one undoable receipt.
    @discardableResult
    func addAgendaBlock(
        taskID: UUID, in window: FreeWindow, estimate: TimeInterval? = nil, now: Date = Date()
    ) async -> Bool {
        guard !isPlacingTask, let task = task(for: taskID), task.dependenciesReady,
              let open = window.upcoming(now: now, minimum: max(15 * 60, estimate ?? 0)),
              let snapshot = daySnapshot,
              snapshot.day.isSameDay(as: PlanningDay(date: open.startAt, timeZone: calendar.timeZone, calendar: calendar))
        else { return false }

        let duration = max(15 * 60, estimate ?? min(open.duration, task.estimatedDuration ?? 60 * 60))
        let end = open.startAt.addingTimeInterval(duration)
        guard !snapshot.blocks.contains(where: { $0.startAt < end && $0.endAt > open.startAt }),
              !snapshot.commitments.contains(where: { $0.startAt < end && $0.endAt > open.startAt })
        else { return false }

        isPlacingTask = true
        defer { isPlacingTask = false }
        let saved = await createBlock(
            title: task.title, start: open.startAt, duration: duration, taskID: task.id, showsReceipt: true
        )
        (saved ? Haptic.commit : Haptic.fail).play()
        return saved
    }

    /// Shows a move's receipt where Plan shows its own. Both live in the same
    /// ledger, so Undo is the same call.
    func adoptMove(_ result: MoveResult) {
        guard let id = result.receiptID, let text = result.receiptText else { return }
        let title = result.taskIDs.count == 1 ? result.taskIDs.first.flatMap { task(for: $0)?.title } : nil
        record(id, PlanReceipt.Copy(text, detail: title))
    }
}

/// A repair that moves a task for the third time asks first.
extension PlanStore {
    private var fitPlan: FitPlanUseCase? {
        moveTasks.map { FitPlanUseCase(moves: $0, ledger: planningRepository) }
    }

    /// The question the staged repair raises; `nil` when it may go ahead.
    func thirdMoveQuestion() async -> ThirdMoveQuestion? {
        guard let scenario = pendingScenario, scenario.source == .repair, let fitPlan,
              let taskID = Self.taskChangingDay(in: scenario.proposedMutations) else { return nil }
        do {
            return try await fitPlan.question(moving: taskID)
        } catch {
            errorMessage = String(localized: "Couldn’t load task.")
            return nil
        }
    }

    /// Saves the answer in place of the staged repair, under the repair's own
    /// receipt so it is not offered again. Whether it was saved.
    func answerThirdMove(_ choice: ThirdMoveChoice, taskID: UUID) async -> Bool {
        guard let fitPlan, let staged = pendingScenario else { return false }
        let source = staged.receiptSource ?? MoveTaskUseCase.receiptSource
        // Home resolves the staged change on screen, so it has to be this one.
        adoptScenario(Self.scenario(staged, answered: choice, title: task(for: taskID)?.title, calendar: workspaceCalendar))
        do {
            let result = try await fitPlan.answer(choice, taskID: taskID, source: source)
            adoptMove(result)
            dismissScenario()
            errorMessage = nil
            await load()
            return true
        } catch {
            adoptScenario(staged)
            errorMessage = String(localized: "Couldn’t move task.")
            return false
        }
    }

    private static func scenario(
        _ staged: PlanningScenario, answered choice: ThirdMoveChoice, title: String?, calendar: Calendar
    ) -> PlanningScenario {
        PlanningScenario(
            source: staged.source,
            receiptSource: staged.receiptSource,
            touchedRecords: staged.touchedRecords,
            proposedMutations: staged.proposedMutations,
            diff: [PlanningScenarioDiff(
                title: title ?? choice.destination.title,
                after: FitCopy.destination(choice.destination, startsFocus: choice == .firstTenMinutes, calendar: calendar),
                receipt: choice.destination.receiptText(calendar: calendar)
            )],
            preview: staged.preview
        )
    }

    private static func taskChangingDay(in mutations: [PlanMutation]) -> UUID? {
        for mutation in mutations {
            switch mutation {
            case let .saveTaskMetadata(before, after) where after.planningDay != nil && before.planningDay != after.planningDay:
                return after.taskID
            case let .batch(values):
                if let found = taskChangingDay(in: values) { return found }
            default:
                continue
            }
        }
        return nil
    }
}

extension PlanStore {
    /// Keeps the week on the person's own first day, also when the setting
    /// changes while Plan is open.
    func followWeekStart(_ weekday: Weekday = WorkspacePreferencesStore.shared.load().weekStartsOn) async {
        guard calendar.firstWeekday != weekday.number else { return }
        calendar = XPCalculationService.weekCalendar(startingOn: weekday, using: calendar)
        await load()
    }

    /// The selected day's size, the same figure its row in the week shows.
    var selectedDaySize: CapacityBudget? {
        weekSnapshot?.days.first { $0.day.isSameDay(as: selectedDay) }?.capacity ?? daySnapshot?.capacity
    }

    /// The selected day with that size, so the canvas, the agenda and their
    /// labels state the figure the header states.
    var sizedDaySnapshot: PlanDaySnapshot? {
        guard var snapshot = daySnapshot else { return nil }
        if let size = selectedDaySize { snapshot.capacity = size }
        return snapshot
    }
}
