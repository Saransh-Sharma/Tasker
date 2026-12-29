import UIKit
import UserNotifications

// Remote-notification registration, the local notification runtime and the
// notification-center delegate. Split out of AppDelegate.swift for the
// file-size ratchet; behaviour is unchanged.
extension AppDelegate {
    // MARK: - Push Notification Handling
    
    // Remote notification registration success/failure callbacks
    /// Executes application.
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        // Token forwarding is intentionally deferred until a push provider is configured.
    }
    
    /// Executes application.
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        logError(
            event: "apns_registration_failed",
            message: "APNs registration failed",
            fields: [
                "error": error.localizedDescription
            ]
        )
    }

    // MARK: - Local Notification Runtime

    /// The system hands over the answer that launched the app only to a delegate
    /// set before launch finishes. Set once the data opened, it was too late and
    /// the answer was lost.
    func application(
        _ application: UIApplication,
        willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if Self.isRunningTests == false { UNUserNotificationCenter.current().delegate = self }
        return true
    }

    func configureLifeBoardNotifications() {
        guard let taskRepository = CompositionRoot.shared.taskDefinitionRepository,
              let notificationService = CompositionRoot.shared.notificationService
        else {
            return
        }

        let orchestrator = TaskNotificationOrchestrator(
            taskRepository: taskRepository,
            notificationService: notificationService,
            gamificationRepository: CompositionRoot.shared.gamificationRepository,
            preferencesStore: .shared,
            reconcileDebounceInterval: 0.35,
            openPlanningTasks: persistentContainer.map { container in
                let planning = CoreDataPlanningRepository(container: container)
                return { try await planning.fetchOpenPlanningTasks() }
            },
            commitments: persistentContainer.map { container in
                let planning = CoreDataPlanningRepository(container: container)
                return { try await planning.fetchCommitments(from: $0, to: $1).commitments }
            }
        )
        orchestrator.startObservingMutations()
        askForPermissionWhenAReminderIsSaved(with: notificationService)
        notificationOrchestrator = orchestrator
        NotificationCoordinator.orchestrator = orchestrator

        let actionHandler = NotificationActionUseCase(
            notificationService: notificationService,
            coordinatorProvider: {
                let container = CompositionRoot.shared
                guard container.isConfiguredForRuntime else { return nil }
                return container.coordinator
            }
        )
        notificationActionHandler = actionHandler
        NotificationCoordinator.actionHandler = actionHandler

        if let notificationCenterAdapter = notificationService as? UserNotificationCenterConfiguring {
            notificationCenterAdapter.registerCategories(NotificationCategories.all())
            notificationCenterAdapter.setDelegate(self)
        } else {
            logError(
                event: "notification_adapter_missing",
                message: "Notification service does not expose platform configuration"
            )
        }

        applyAnswersGivenOutsideTheApp()

        notificationService.fetchAuthorizationStatus { status in
            switch status {
            case .notDetermined:
                break
            case .authorized, .provisional, .ephemeral:
                orchestrator.reconcile(reason: "app_launch_authorized")
            case .denied:
                break
            }
        }
    }

    /// Widget taps and notification answers that came while the data was closed.
    private func applyAnswersGivenOutsideTheApp() {
        guard AppDelegate.isWriteClosed == false else { return }
        Task { @MainActor in
            await NotificationReplyCenter.shared.applyWaiting()
            guard V2FeatureFlags.interactiveTaskWidgetsEnabled else { return }
            await Self.applyHabitWidgetTaps(with: CompositionRoot.shared.coordinator, router: FoundationCoordinator.shared.router)
        }
    }

    /// The one path for habit widget taps: at launch, and when the app returns.
    static func applyHabitWidgetTaps(with coordinator: UseCaseCoordinator, router: AppRouter) async {
        guard await HabitWidgetTaps.shared.apply(with: coordinator.habitTodayLogger) > 0 else { return }
        TaskListWidgetSnapshotService.shared.scheduleRefresh(reason: "habit_widget_amount")
        NotificationCenter.default.post(name: .homeHabitMutation, object: nil)
        if let receipt = HabitWidgetTaps.shared.takeReceipt() { router.shellReceipt = receipt }
    }

    /// A saved reminder is the moment the question makes sense. Without it,
    /// the time showed on the task and no alert ever came.
    private func askForPermissionWhenAReminderIsSaved(with service: NotificationServiceProtocol) {
        NotificationCenter.default.addObserver(forName: .lifeboardReminderSaved, object: nil, queue: .main) { [weak self] _ in
            service.requestPermission { granted in
                guard granted else { return }
                Task { @MainActor in self?.reconcileNotifications(reason: "reminder_saved") }
            }
        }
    }

    func reconcileNotifications(reason: String = "manual") {
        notificationOrchestrator?.reconcile(reason: reason)
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        logWarning(
            event: "notification_delivered",
            message: "Notification delivered while app is foreground",
            fields: [
                "id": notification.request.identifier
            ]
        )
        if #available(iOS 14.0, *) {
            completionHandler([.banner, .badge, .sound])
        } else {
            completionHandler([.alert, .badge, .sound])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        if let reply = NotificationReply(identifier: response.actionIdentifier) {
            answer(reply, to: response.notification, completion: completionHandler)
            return
        }
        guard let notificationActionHandler else {
            completionHandler()
            return
        }
        // Tapping the notification itself opens its subject. While onboarding
        // covers the window that navigation would land behind it and be lost,
        // so it waits for onboarding to close. Action buttons (complete,
        // snooze) still run at once: they change data, not the screen.
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let sceneDelegate = UIApplication.shared.connectedScenes
               .compactMap({ $0.delegate as? SceneDelegate })
               .first(where: \.isAppWideEventTarget) {
            let identifier = response.actionIdentifier
            let request = response.notification.request
            let deferred = sceneDelegate.deferWhileOnboardingCovers {
                notificationActionHandler.handleAction(
                    identifier: identifier,
                    request: request,
                    completion: {}
                )
            }
            if deferred {
                completionHandler()
                return
            }
        }
        notificationActionHandler.handleAction(
            identifier: response.actionIdentifier,
            request: response.notification.request,
            completion: completionHandler
        )
    }

    /// Runs with the app closed and no screen: nothing here needs Home.
    private func answer(
        _ reply: NotificationReply,
        to notification: UNNotification,
        completion: @escaping @Sendable () -> Void
    ) {
        if reply == .tomorrowMorning || reply.minutesLater != nil {
            // Showing it again needs no data, so a cold launch can do it too.
            let handler = notificationActionHandler ?? NotificationActionUseCase(
                notificationService: LocalNotificationService(),
                coordinatorProvider: { nil }
            )
            handler.handleAction(identifier: reply.identifier, request: notification.request, completion: completion)
            return
        }
        NotificationReplyCenter.shared.receive(reply, to: notification.request, deliveredAt: notification.date)
        let background = UIApplication.shared.beginBackgroundTask(withName: "NotificationReply")
        Task { @MainActor in
            await NotificationReplyCenter.shared.applyWaiting()
            completion()
            UIApplication.shared.endBackgroundTask(background)
        }
    }
}
