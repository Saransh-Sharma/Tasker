import Foundation
import UIKit
import UserNotifications

/// Notification action bridge. Dependencies are immutable and callbacks are hopped back to the main actor.
public final class NotificationActionUseCase: @unchecked Sendable {
    private let notificationService: NotificationServiceProtocol
    private let coordinatorProvider: () -> UseCaseCoordinator?
    private let routeBus: NotificationRouteBus
    private let preferencesStore: NotificationPreferencesStore
    private let calendar: Calendar
    private let now: () -> Date
    private let actionCompletionTimeoutSeconds: TimeInterval = 4

    /// Initializes a new instance.
    public init(
        notificationService: NotificationServiceProtocol,
        coordinatorProvider: @escaping () -> UseCaseCoordinator?,
        routeBus: NotificationRouteBus = .shared,
        preferencesStore: NotificationPreferencesStore = .shared,
        calendar: Calendar = .current,
        now: @escaping () -> Date = Date.init
    ) {
        self.notificationService = notificationService
        self.coordinatorProvider = coordinatorProvider
        self.routeBus = routeBus
        self.preferencesStore = preferencesStore
        self.calendar = calendar
        self.now = now
    }

    public func handleAction(identifier: String, request: UNNotificationRequest) {
        handleAction(identifier: identifier, request: request, completion: {})
    }

    public func handleAction(
        identifier: String,
        request: UNNotificationRequest,
        completion: @escaping @Sendable () -> Void
    ) {
        let finish = completionGate(completion)
        DispatchQueue.main.asyncAfter(deadline: .now() + actionCompletionTimeoutSeconds) {
            finish()
        }

        if identifier == UNNotificationDefaultActionIdentifier || identifier == NotificationActionID.open.rawValue,
           let link = NotificationSubjectLink.url(from: request.content.userInfo) {
            // Through the scene's URL handling, which also waits out onboarding.
            Task { @MainActor in _ = await UIApplication.shared.open(link) }
            logWarning(event: "notification_opened", message: "Opened reminder subject", fields: ["id": request.identifier])
            finish()
            return
        }

        if identifier == UNNotificationDefaultActionIdentifier {
            let route = routeFrom(request: request)
            routeBus.post(route: route)
            logWarning(event: "notification_opened", message: "Notification opened", fields: ["id": request.identifier])
            finish()
            return
        }

        if identifier == NotificationReply.tomorrowMorning.identifier {
            snooze(request: request, until: tomorrowMorning())
            finish()
            return
        }

        guard let action = NotificationActionID(rawValue: identifier) else {
            finish()
            return
        }

        switch action {
        case .open:
            routeBus.post(route: routeFrom(request: request))
            logWarning(event: "notification_opened", message: "Opened from action", fields: ["id": request.identifier])
            finish()
        case .openToday:
            routeBus.post(route: .homeToday(taskID: taskID(from: request)))
            logWarning(event: "notification_opened", message: "Opened today from action", fields: ["id": request.identifier])
            finish()
        case .openWeeklyPlanner:
            routeBus.post(route: .weeklyPlanner)
            logWarning(event: "notification_opened", message: "Opened weekly planner from action", fields: ["id": request.identifier])
            finish()
        case .openWeeklyReview:
            routeBus.post(route: .weeklyReview)
            logWarning(event: "notification_opened", message: "Opened weekly review from action", fields: ["id": request.identifier])
            finish()
        case .openDone:
            routeBus.post(route: .homeDone)
            logWarning(event: "notification_opened", message: "Opened done from action", fields: ["id": request.identifier])
            finish()
        case .complete:
            completeTask(from: request, completion: finish)
        case .snooze15m:
            snooze(request: request, minutes: 15)
            finish()
        case .snooze30m:
            snooze(request: request, minutes: 30)
            finish()
        case .snooze60m:
            snooze(request: request, minutes: 60)
            finish()
        }
    }

    private func completeTask(from request: UNNotificationRequest, completion: @escaping @Sendable () -> Void) {
        guard let taskID = taskID(from: request) else {
            completion()
            return
        }
        guard let coordinator = coordinatorProvider() else {
            completion()
            return
        }
        coordinator.completeTaskDefinition.setCompletion(taskID: taskID, to: true) { result in
            guard case .success = result else {
                logError(event: "notification_task_unsaved", message: "Could not complete the task from a reminder")
                completion()
                return
            }
            self.cancelTaskBoundNotifications(taskID: taskID, completion: completion)
        }
    }

    func cancelTaskBoundNotifications(taskID: UUID, completion: (@Sendable () -> Void)? = nil) {
        notificationService.pendingRequests { pending in
            let taskIDString = taskID.uuidString
            let ids = pending
                .filter { reminder in
                    // A focus timer may mention the same task. Its end alert
                    // still belongs to the active session.
                    guard NotificationOwner(identifier: reminder.id) == .tasks else { return false }
                    if let boundID = reminder.taskID { return boundID == taskID }
                    return reminder.id.split(separator: ".").contains { $0.uppercased() == taskIDString }
                }
                .map(\.id)
            self.notificationService.cancel(ids: ids)
            completion?()
        }
    }

    private func tomorrowMorning() -> Date {
        let today = calendar.startOfDay(for: now())
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        return calendar.date(bySettingHour: NotificationReply.morningHour, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    private func snooze(request: UNNotificationRequest, minutes: Int) {
        snooze(request: request, until: now().addingTimeInterval(TimeInterval(minutes * 60)))
    }

    private func snooze(request: UNNotificationRequest, until provisionalFireDate: Date) {
        let currentKind = kind(from: request)
        let kind: LocalNotificationKind
        switch currentKind {
        case .morningPlan, .snoozedMorning:
            kind = .snoozedMorning
        case .nightlyRetrospective, .snoozedNightly:
            kind = .snoozedNightly
        default:
            kind = .snoozedTask
        }

        let route = routeFrom(request: request)
        let fireDate = adjustedSnoozeFireDate(provisionalFireDate, for: kind)
        let taskID = taskID(from: request)
        let requestID = LaterReminder.identifier(for: request.identifier)

        notificationService.schedule(
            request: LocalNotificationRequest(
                id: requestID,
                kind: kind,
                title: request.content.title,
                body: LaterReminder.body(for: request),
                fireDate: fireDate,
                route: route,
                taskID: taskID,
                categoryIdentifier: request.content.categoryIdentifier.isEmpty ? nil : request.content.categoryIdentifier,
                userInfo: LaterReminder.carriedInfo(from: request.content.userInfo, now: now())
            )
        )

        logWarning(
            event: "notification_snoozed",
            message: "Notification snoozed",
            fields: [
                "notification_id": request.identifier,
                "snooze_minutes": String(Int(fireDate.timeIntervalSince(now()) / 60))
            ]
        )
    }

    private func taskID(from request: UNNotificationRequest) -> UUID? {
        let raw = request.content.userInfo[LocalNotificationRequest.UserInfoKey.taskID] as? String
        return raw.flatMap(UUID.init(uuidString:))
    }

    private func kind(from request: UNNotificationRequest) -> LocalNotificationKind {
        let raw = request.content.userInfo[LocalNotificationRequest.UserInfoKey.kind] as? String
        return raw.flatMap(LocalNotificationKind.init(rawValue:)) ?? .taskReminder
    }

    private func routeFrom(request: UNNotificationRequest) -> NotificationRoute {
        let payload = request.content.userInfo[LocalNotificationRequest.UserInfoKey.route] as? String
        return NotificationRoute.from(
            payload: payload ?? "home_today",
            fallbackTaskID: taskID(from: request)
        )
    }

    private func completionGate(_ completion: @escaping @Sendable () -> Void) -> @Sendable () -> Void {
        final class CompletionGate: @unchecked Sendable {
            private let lock = NSLock()
            private var completed = false

            func claim() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                guard completed == false else { return false }
                completed = true
                return true
            }
        }
        let gate = CompletionGate()
        return {
            guard gate.claim() else { return }
            completion()
        }
    }

    private func adjustedSnoozeFireDate(_ fireDate: Date, for kind: LocalNotificationKind) -> Date {
        let preferences = preferencesStore.load()
        guard preferences.quietHoursEnabled else { return fireDate }
        guard shouldApplyQuietHoursToSnooze(kind: kind, preferences: preferences) else { return fireDate }
        guard isDateInQuietHours(fireDate, preferences: preferences) else { return fireDate }
        return nextAllowedDate(after: fireDate, preferences: preferences)
    }

    private func shouldApplyQuietHoursToSnooze(
        kind: LocalNotificationKind,
        preferences: NotificationPreferences
    ) -> Bool {
        switch kind {
        case .snoozedTask:
            return preferences.quietHoursAppliesToTaskAlerts
        case .snoozedMorning, .snoozedNightly:
            return preferences.quietHoursAppliesToDailySummaries
        default:
            return false
        }
    }

    private func isDateInQuietHours(_ date: Date, preferences: NotificationPreferences) -> Bool {
        let startMinutes = preferences.quietHoursStartHour * 60 + preferences.quietHoursStartMinute
        let endMinutes = preferences.quietHoursEndHour * 60 + preferences.quietHoursEndMinute
        guard startMinutes != endMinutes else { return false }

        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let currentMinutes = hour * 60 + minute

        if startMinutes < endMinutes {
            return currentMinutes >= startMinutes && currentMinutes < endMinutes
        }
        return currentMinutes >= startMinutes || currentMinutes < endMinutes
    }

    private func nextAllowedDate(after date: Date, preferences: NotificationPreferences) -> Date {
        let startMinutes = preferences.quietHoursStartHour * 60 + preferences.quietHoursStartMinute
        let endMinutes = preferences.quietHoursEndHour * 60 + preferences.quietHoursEndMinute
        guard startMinutes != endMinutes else { return date }

        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let currentMinutes = hour * 60 + minute
        let dayStart = calendar.startOfDay(for: date)
        let endTimeForDay = calendar.date(
            bySettingHour: preferences.quietHoursEndHour,
            minute: preferences.quietHoursEndMinute,
            second: 0,
            of: dayStart
        ) ?? date

        if startMinutes < endMinutes {
            return endTimeForDay > date ? endTimeForDay : date
        }
        if currentMinutes >= startMinutes {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
            return calendar.date(
                bySettingHour: preferences.quietHoursEndHour,
                minute: preferences.quietHoursEndMinute,
                second: 0,
                of: nextDay
            ) ?? date
        }
        return endTimeForDay > date ? endTimeForDay : date
    }
}
