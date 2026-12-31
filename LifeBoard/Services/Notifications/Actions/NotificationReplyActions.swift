import Foundation
import LifeBoardDomain

/// What each answer changes, through the use cases the app's own screens use.
/// Every one can run twice without changing anything the second time.

struct HabitReminderReply: Sendable {
    let logger: HabitTodayLogger

    /// Logs the day the reminder was about. Nil when that day already has as
    /// much or more.
    func log(_ reply: NotificationReply, habitID: UUID, on day: Date) async throws -> HabitLogReceipt? {
        let row = try await logger.row(habitID)
        let target = row.targetConfig?.effectiveTarget ?? .binary
        guard let goal = HabitAmountRule.target(for: target) else {
            return try await logger.log(row, change: .set(1), on: day)
        }
        let small = HabitAmountRule.countingAmount(for: row.targetConfig) ?? goal
        let amount = reply == .habitSmall ? small : goal
        guard try await logger.snapshot(of: habitID, on: day).amount < amount else { return nil }
        return try await logger.log(row, change: .set(amount), on: day)
    }
}

struct DoseReminderReply: Sendable {
    let repository: any PhaseIIRepository
    var reminders: any MedicationReminderCenter = SystemMedicationReminderCenter()
    var calendar: Calendar = .current

    /// False when there is no such dose, or it already has an answer.
    func save(_ reply: QueuedNotificationReply) async throws -> Bool {
        let status: MedicationEventStatus
        switch reply.reply {
        case .doseTaken: status = .taken
        case .doseSkipped: status = .skipped
        case .doseSnooze: status = .snoozed
        default: return false
        }
        guard let (dose, saved) = try await dose(for: reply),
              MedicationDoseSchedule.isOpen(dose) || dose.status == .snoozed else { return false }
        try await MedicationDoseLog(repository: repository, reminders: reminders).save(
            MedicationDoseSchedule.resolved(dose, as: status, at: reply.answeredAt),
            replacing: saved
        )
        return true
    }

    /// The dose, and the saved copy when there is one: the app may not have
    /// opened since the dose came due.
    private func dose(
        for reply: QueuedNotificationReply
    ) async throws -> (dose: MedicationEventValue, saved: MedicationEventValue?)? {
        let events = try await repository.fetchMedicationEvents(from: .distantPast, to: .distantFuture)
        let parts = LaterReminder.original(reply.notificationID).split(separator: ".").map(String.init)
        // "lifeboard.medication.dose.<dose>" or "lifeboard.medication.<schedule>.<day>".
        guard parts.count == 4 else { return nil }
        if parts[2] == "dose" {
            let saved = events.first { $0.id == UUID(uuidString: parts[3]) }
            return saved.map { ($0, $0) }
        }
        let schedules = try await repository.fetchMedicationSchedules(medicationID: nil)
        let medications = try await repository.fetchMedications()
        guard let schedule = schedules.first(where: { $0.id == UUID(uuidString: parts[2]) }),
              let medication = medications.first(where: { $0.id == schedule.medicationID }),
              // A minute's grace: the system can deliver a moment early.
              let due = MedicationDoseSchedule.nextDose(
                  for: schedule, of: medication, after: reply.aboutAt.addingTimeInterval(-60), calendar: calendar
              ),
              calendar.isDate(due.scheduledAt, inSameDayAs: reply.aboutAt) else { return nil }
        let saved = events.first { $0.id == due.id }
        return (saved ?? due, saved)
    }
}

struct FocusEndReply: Sendable {
    let commands: FocusSessionCommands

    /// Ten more minutes. The wait between the end and the tap is a pause, not
    /// focus. False when the session is over or still has time left.
    func addTime(sessionID: UUID, at date: Date) async throws -> Bool {
        guard var session = try await commands.repository.session(id: sessionID) else { return false }
        let companion = try? await commands.companionStore.companion(sessionID: sessionID, now: date)
        if session.state == .running {
            let end = FocusStartupRepairPolicy.plannedEnd(for: session, companion: companion)
            guard session.targetDuration > 0, date.addingTimeInterval(0.5) >= end else { return false }
            session = try await commands.pause(sessionID: sessionID, at: end).session
        }
        guard session.canAddTime(companion: companion) else { return false }
        _ = try await commands.resume(sessionID: sessionID, at: date)
        return true
    }

    /// Finishes the session at its planned end, whenever the tap came.
    func finish(sessionID: UUID, at date: Date) async throws {
        guard let session = try await commands.repository.session(id: sessionID), session.state != .ended else { return }
        var end = date
        if session.state == .running, session.targetDuration > 0 {
            let companion = try? await commands.companionStore.companion(sessionID: sessionID, now: date)
            end = min(date, FocusStartupRepairPolicy.plannedEnd(for: session, companion: companion))
        }
        _ = try await commands.end(sessionID: sessionID, outcome: .completed, at: end)
    }
}

struct EveningMoveReply: Sendable {
    struct Outcome: Equatable {
        let result: MoveResult
        /// Tasks left where they are: this would have been their third move,
        /// and that is a question, not something a button answers for them.
        let needsChoice: Int

        /// "2 tasks moved to Tomorrow · 1 needs a choice". Nil when nothing happened.
        var receiptText: String? {
            let choice: String? = switch needsChoice {
            case 0: nil
            case 1: String(localized: "1 needs a choice")
            default: String(localized: "\(needsChoice) need a choice")
            }
            let facts = [result.receiptText, choice].compactMap { $0 }
            return facts.isEmpty ? nil : facts.joined(separator: RowFact.separator)
        }
    }

    let moves: MoveTaskUseCase

    /// Moves the tasks the button counted to the day after that evening, or to
    /// today when that day has passed too.
    func move(_ taskIDs: [UUID], from evening: Date, now: Date = Date()) async throws -> Outcome {
        var found: [MovableTask] = []
        for id in taskIDs {
            // One task deleted since must not keep the others from moving.
            found += (try? await moves.tasks(ids: [id])) ?? []
        }
        // None at all is more likely a store that would not read: try again later.
        if found.isEmpty { _ = try await moves.tasks(ids: taskIDs) }

        let stillOpen = found.filter { !$0.isComplete }.map {
            PlanningTaskSummary(
                id: $0.id, title: "", dueDate: $0.state.dueDate, metadata: $0.planning,
                scheduledStartAt: $0.state.scheduledStartAt
            )
        }
        let listed = TodaysOpenTasks.all(in: stillOpen, on: evening, calendar: moves.calendar)
        let included = Set(listed.map(\.id))
        found.removeAll { !included.contains($0.id) }
        let next = moves.calendar.date(byAdding: .day, value: 1, to: evening) ?? now
        let destination = MoveDestination.day(max(next, now)).resolved(now: now, calendar: moves.calendar)
        let rule = TaskMoveRule(now: now, calendar: moves.calendar)
        let asking = Set(found.filter { task in
            task.isComplete == false && ThirdMove.asks(moveCount: task.state.moveCount)
                && rule.mutations(moving: task, to: destination).isEmpty == false
        }.map(\.id))
        let result = try await moves.move(
            taskIDs: found.map(\.id).filter { asking.contains($0) == false }, to: destination, now: now,
            matching: Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        )
        return Outcome(result: result, needsChoice: asking.count)
    }
}

extension HabitTodayLogger {
    /// The habit, or `habitNotFound` when it was deleted.
    func row(_ habitID: UUID) async throws -> HabitLibraryRow {
        let row = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HabitLibraryRow?, Error>) in
            library.execute(habitID: habitID, includeArchived: true) { continuation.resume(with: $0) }
        }
        guard let row else { throw HabitRuntimeError.habitNotFound }
        return row
    }
}

extension UseCaseCoordinator {
    var habitTodayLogger: HabitTodayLogger {
        HabitTodayLogger(
            library: getHabitLibrary, history: getHabitHistory,
            resolve: resolveHabitOccurrence, reset: resetHabitOccurrence, amounts: logHabitAmount
        )
    }
}
