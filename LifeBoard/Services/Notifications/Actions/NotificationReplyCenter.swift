import Foundation
import LifeBoardDomain
import LifeBoardUI
import UIKit
import UserNotifications

/// Answers given on a notification. One that changes data is written to disk
/// first, then applied as soon as the app's data is open, with or without a
/// screen.
@MainActor
final class NotificationReplyCenter {
    typealias Apply = @MainActor (QueuedNotificationReply) async -> NotificationReplyDrain.Outcome

    static let shared = NotificationReplyCenter(
        queue: .shared,
        // The app may be suspended as soon as the answer returns.
        schedule: { NotificationGate.shared.submit($0, owner: .init(identifier: $0.identifier), immediately: true) },
        prepare: { await NotificationReplyRuntime.whenReady()?.apply }
    )

    private let queue: NotificationReplyQueue
    private let drain: NotificationReplyDrain
    private let schedule: (UNNotificationRequest) -> Void
    /// Waits for the app's data. Nil when it did not open.
    private let prepare: @MainActor () async -> Apply?
    private let now: () -> Date

    init(
        queue: NotificationReplyQueue,
        schedule: @escaping (UNNotificationRequest) -> Void,
        prepare: @escaping @MainActor () async -> Apply?,
        now: @escaping () -> Date = { Date() }
    ) {
        self.queue = queue
        self.schedule = schedule
        self.prepare = prepare
        self.now = now
        drain = NotificationReplyDrain(queue: queue, now: now)
    }

    /// Everything that must not be lost has happened when this returns; the
    /// rest is `applyWaiting()`.
    func receive(_ reply: NotificationReply, to request: UNNotificationRequest, deliveredAt: Date) {
        switch reply {
        case .habitLater:
            repeatLater(request, deliveredAt: deliveredAt, after: 60 * 60)
        case .doseSnooze:
            // The dose's own reminder replaces this one once it is saved.
            repeatLater(request, deliveredAt: deliveredAt, after: MedicationDoseSchedule.snoozeInterval)
        default:
            break
        }
        guard reply.changesData else { return }
        queue.add(QueuedNotificationReply(reply, to: request, deliveredAt: deliveredAt, answeredAt: now()))
    }

    @discardableResult
    func applyWaiting() async -> Int {
        guard queue.waiting.isEmpty == false, let apply = await prepare() else { return 0 }
        return await drain.run(apply)
    }

    private func repeatLater(_ request: UNNotificationRequest, deliveredAt: Date, after interval: TimeInterval) {
        schedule(LaterReminder.request(repeating: request, deliveredAt: deliveredAt, after: interval))
    }
}

/// The app's data, for answers. Built from the open store, not from a screen.
@MainActor
struct NotificationReplyRuntime {
    /// Awards the focus XP a finished session earns; it has to outlive `end`.
    private static var focusXP: FocusCompletionXPSubscriber?
    private static var focusCommands: FocusSessionCommands?

    let coordinator: UseCaseCoordinator
    let planning: CoreDataPlanningRepository
    let track: any PhaseIIRepository

    /// The system allows about half a minute for an answer.
    static func whenReady() async -> NotificationReplyRuntime? {
        guard let container = await AppDelegate.readyWritableContainer(timeout: .seconds(20)),
              CompositionRoot.shared.isConfiguredForRuntime else { return nil }
        return NotificationReplyRuntime(
            coordinator: CompositionRoot.shared.coordinator,
            planning: CoreDataPlanningRepository(container: container),
            track: CoreDataLifeBoardPhaseIIRepository(container: container)
        )
    }

    func apply(_ reply: QueuedNotificationReply) async -> NotificationReplyDrain.Outcome {
        do {
            return try await save(reply) ? .applied : .impossible
        } catch HabitRuntimeError.habitNotFound, HabitRuntimeError.occurrenceNotFound {
            return .impossible
        } catch is MedicationScheduleServiceError {
            return .impossible
        } catch {
            logError(
                event: "notification_reply_unapplied",
                message: "Could not apply a notification answer",
                fields: ["reply": reply.reply.rawValue, "error": String(describing: error)]
            )
            return .retryLater
        }
    }

    private func save(_ reply: QueuedNotificationReply) async throws -> Bool {
        switch reply.reply {
        case .completeTask:
            guard let taskID = reply.subjectID else { return false }
            try await complete(taskID)
            return true
        case .moveToTomorrow:
            let moves = planning.moveTasks
            let outcome = try await EveningMoveReply(moves: moves).move(reply.taskIDs, from: reply.aboutAt)
            let router = FoundationCoordinator.shared.router
            guard let receipt = ShellReceipt.eveningMove(outcome, moves: moves, evening: reply.aboutAt, router: router) else {
                return false
            }
            router.shellReceipt = receipt
            return true
        case .habitDone, .habitSmall:
            guard let habitID = reply.subjectID else { return false }
            let logger = coordinator.habitTodayLogger
            if let receipt = try await HabitReminderReply(logger: logger).log(reply.reply, habitID: habitID, on: reply.aboutAt) {
                TaskListWidgetSnapshotService.shared.scheduleRefresh(reason: "habit_notification_reply")
                FoundationCoordinator.shared.router.shellReceipt = .habitLogs([receipt], message: receipt.message, logger: logger)
            }
            return true
        case .doseTaken, .doseSkipped, .doseSnooze:
            let isSaved = try await DoseReminderReply(repository: track).save(reply)
            if isSaved {
                NotificationGate.shared.submitRemoval(ids: [LaterReminder.identifier(for: reply.notificationID)])
                announceTrackAndPlan()
            }
            return isSaved
        case .focusMoreTime:
            guard let sessionID = reply.subjectID else { return false }
            let isAdded = try await FocusEndReply(commands: commands).addTime(sessionID: sessionID, at: reply.answeredAt)
            if isAdded { announceTrackAndPlan() }
            return isAdded
        case .focusMarkDone:
            guard let sessionID = reply.subjectID else { return false }
            try await FocusEndReply(commands: commands).finish(sessionID: sessionID, at: reply.answeredAt)
            if let taskID = try await planning.session(id: sessionID)?.taskID { try await complete(taskID) }
            announceTrackAndPlan()
            return true
        case .inFifteenMinutes, .inThirtyMinutes, .inAnHour, .tomorrowMorning, .habitLater:
            return false
        }
    }

    private func complete(_ taskID: UUID) async throws {
        _ = try await coordinator.completeTaskDefinition.setCompletionAsync(taskID: taskID, to: true)
        NotificationCoordinator.actionHandler?.cancelTaskBoundNotifications(taskID: taskID)
    }

    /// Track, Plan, Focus and Home reload what changed outside them.
    private func announceTrackAndPlan() {
        NotificationCenter.default.post(name: .foundationDomainMaintenanceCommitted, object: nil)
    }

    private var commands: FocusSessionCommands {
        if let commands = Self.focusCommands { return commands }
        let commands = FocusSessionCommands(repository: planning, titleResolver: { [planning] session in
            guard let taskID = session.taskID else { return nil }
            return try? await planning.focusTaskTitle(taskID: taskID)
        })
        Self.focusCommands = commands
        Self.focusXP = FocusCompletionXPSubscriber(events: commands.completionEvents, engine: coordinator.gamificationEngine)
        return commands
    }
}

extension ShellReceipt {
    /// What the evening's button did. "Choose" opens Close the day, where the
    /// tasks it would not move for a third time are waiting.
    @MainActor
    static func eveningMove(
        _ outcome: EveningMoveReply.Outcome, moves: MoveTaskUseCase, evening: Date, router: AppRouter
    ) -> ShellReceipt? {
        guard let text = outcome.receiptText else { return nil }
        var undo: (@MainActor () async -> Bool)?
        if outcome.result.receiptID != nil {
            undo = { @MainActor in
                do {
                    try await moves.undo(outcome.result)
                    return true
                } catch {
                    logError(event: "evening_move_undo_unsaved", message: "Could not undo a move", fields: ["error": String(describing: error)])
                    return false
                }
            }
        }
        let destination: ReceiptBar.Destination? = outcome.needsChoice == 0 ? nil : ReceiptBar.Destination(
            title: String(localized: "Choose"),
            action: { MainActor.assumeIsolated { router.push(.dayClose(evening), in: .home) } }
        )
        return ShellReceipt(message: text, destination: destination, undo: undo)
    }
}
