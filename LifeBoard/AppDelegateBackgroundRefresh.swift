import UIKit
import Synchronization
@preconcurrency import Dispatch
import BackgroundTasks

// BGTask does not expose an initializer. Exercise the same callback with a
// test request, without registering tasks in the host app or using private APIs.
protocol BackgroundRefreshRequest: AnyObject, Sendable {
    var supportsAppRefresh: Bool { get }
    func installExpiration(_ handler: @escaping @Sendable () -> Void)
    func setTaskCompleted(success: Bool)
}

extension BGTask: BackgroundRefreshRequest {
    var supportsAppRefresh: Bool { self is BGAppRefreshTask }

    func installExpiration(_ handler: @escaping @Sendable () -> Void) {
        expirationHandler = handler
    }
}

/// A launch callback may arrive off-main. An expiration can also race a
/// repository callback. Only the first result can complete the system task.
final class BackgroundRefreshExecution: Sendable {
    private let request: Mutex<(any BackgroundRefreshRequest)?>

    private init(_ request: any BackgroundRefreshRequest) {
        self.request = Mutex(request)
    }

    var isRunning: Bool { request.withLock { $0 != nil } }

    func finish(success: Bool) {
        let pending = request.withLock { value in
            defer { value = nil }
            return value
        }
        // Calling the OS outside the lock also allows a reentrant expiration.
        pending?.setTaskCompleted(success: success)
    }

    static func handler(
        _ start: @escaping @MainActor @Sendable (BackgroundRefreshExecution) async -> Void
    ) -> @Sendable (any BackgroundRefreshRequest) -> Void {
        { request in
            let execution = BackgroundRefreshExecution(request)
            request.installExpiration { execution.finish(success: false) }
            guard request.supportsAppRefresh else {
                execution.finish(success: false)
                return
            }
            Task { @MainActor in
                guard execution.isRunning else { return }
                await start(execution)
            }
        }
    }
}

extension AppDelegate {
    func registerBackgroundTasks() {
        guard Self.isRunningTests == false else { return }
        registerRefresh(identifier: occurrenceRefreshTaskIdentifier) { delegate, execution in
            await delegate.handleOccurrenceRefresh(task: execution)
        }
        registerRefresh(identifier: remindersRefreshTaskIdentifier) { delegate, execution in
            await delegate.handleRemindersRefresh(task: execution)
        }
    }

    private func registerRefresh(
        identifier: String,
        start: @escaping @MainActor @Sendable (AppDelegate, BackgroundRefreshExecution) async -> Void
    ) {
        let handler = BackgroundRefreshExecution.handler { [weak self] execution in
            guard let self else {
                execution.finish(success: false)
                return
            }
            await start(self, execution)
        }
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: identifier,
            using: .main,
            launchHandler: handler
        )
    }

    // A background launch can beat asynchronous store setup. The coordinator
    // accessor asserts readiness, so wait for the same gate as Live Activities.
    private static func readyForRefresh(_ task: BackgroundRefreshExecution) async -> Bool {
        guard await readyWritableContainer() != nil,
              CompositionRoot.shared.isConfiguredForRuntime,
              task.isRunning else {
            task.finish(success: false)
            return false
        }
        return true
    }

    /// Executes scheduleOccurrenceRefresh.
    func scheduleOccurrenceRefresh() {
        guard Self.isRunningTests == false else { return }
        let request = BGAppRefreshTaskRequest(identifier: occurrenceRefreshTaskIdentifier)
        request.earliestBeginDate = Calendar.current.date(byAdding: .hour, value: 12, to: Date())
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logWarning(
                event: "bg_refresh_schedule_failed",
                message: "Failed to schedule V3 occurrence refresh task",
                fields: ["error": error.localizedDescription]
            )
        }
    }

    /// Executes scheduleRemindersRefresh.
    func scheduleRemindersRefresh() {
        guard Self.isRunningTests == false else { return }
        let request = BGAppRefreshTaskRequest(identifier: remindersRefreshTaskIdentifier)
        request.earliestBeginDate = Calendar.current.date(byAdding: .hour, value: 6, to: Date())
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logWarning(
                event: "bg_reminders_schedule_failed",
                message: "Failed to schedule reminders background refresh task",
                fields: ["error": error.localizedDescription]
            )
        }
    }

    /// Executes handleOccurrenceRefresh.
    private func handleOccurrenceRefresh(task: BackgroundRefreshExecution) async {
        scheduleOccurrenceRefresh()

        guard await Self.readyForRefresh(task) else { return }
        let coordinator = CompositionRoot.shared.coordinator
        let generateUseCase = coordinator.generateOccurrences
        let maintain = coordinator.maintainOccurrences
        let purge = coordinator.purgeExpiredTombstones

        generateUseCase.execute(daysAhead: 14) { result in
            guard task.isRunning else { return }
            switch result {
            case .success:
                maintain.execute { maintainResult in
                    guard task.isRunning else { return }
                    switch maintainResult {
                    case .success:
                        purge.execute { purgeResult in
                            switch purgeResult {
                            case .success:
                                task.finish(success: true)
                            case .failure(let error):
                                logWarning(
                                    event: "bg_tombstone_purge_failed",
                                    message: "Tombstone purge failed in background refresh",
                                    fields: ["error": error.localizedDescription]
                                )
                                task.finish(success: false)
                            }
                        }
                    case .failure(let error):
                        logWarning(
                            event: "bg_maintenance_failed",
                            message: "Occurrence maintenance failed in background refresh",
                            fields: ["error": error.localizedDescription]
                        )
                        task.finish(success: false)
                    }
                }
            case .failure(let error):
                logWarning(
                    event: "bg_refresh_execute_failed",
                    message: "Occurrence generation failed in background refresh",
                    fields: ["error": error.localizedDescription]
                )
                task.finish(success: false)
            }
        }
    }

    /// Executes handleRemindersRefresh.
    private func handleRemindersRefresh(task: BackgroundRefreshExecution) async {
        scheduleRemindersRefresh()

        guard V2FeatureFlags.remindersSyncEnabled, V2FeatureFlags.remindersBackgroundRefreshEnabled else {
            task.finish(success: true)
            return
        }

        guard await Self.readyForRefresh(task) else { return }
        let reconcileUseCase = CompositionRoot.shared.coordinator.reconcileExternalReminders
        guard let externalRepository = CompositionRoot.shared.externalSyncRepository else {
            logWarning(
                event: "bg_reminders_missing_dependencies",
                message: "Skipping reminders refresh because V3 sync dependencies are unavailable",
                fields: [:]
            )
            task.finish(success: false)
            return
        }

        externalRepository.fetchContainerMappings { result in
            guard task.isRunning else { return }
            switch result {
            case .failure(let error):
                logWarning(
                    event: "bg_reminders_fetch_mappings_failed",
                    message: "Failed to load external container mappings for reminders refresh",
                    fields: ["error": error.localizedDescription]
                )
                task.finish(success: false)
            case .success(let mappings):
                let syncedMappings = mappings.filter { $0.provider == "apple_reminders" && $0.syncEnabled }
                guard syncedMappings.isEmpty == false else {
                    task.finish(success: true)
                    return
                }

                Self.processReminderReconcileQueue(
                    task: task,
                    mappings: syncedMappings,
                    index: 0,
                    reconcileUseCase: reconcileUseCase,
                    externalRepository: externalRepository,
                    failureCount: 0
                )
            }
        }
    }

    /// Executes processReminderReconcileQueue.
    nonisolated private static func processReminderReconcileQueue(
        task: BackgroundRefreshExecution,
        mappings: [ExternalContainerMapDefinition],
        index: Int,
        reconcileUseCase: ReconcileExternalRemindersUseCase,
        externalRepository: ExternalSyncRepositoryProtocol,
        failureCount: Int
    ) {
        guard task.isRunning else { return }
        guard index < mappings.count else {
            task.finish(success: failureCount == 0)
            return
        }

        let mapping = mappings[index]
        let completionGate = ReminderReconcileCompletionGate()
        let timeoutItem = DispatchWorkItem {
            guard completionGate.claim(), task.isRunning else { return }
            logWarning(
                event: "bg_reminders_project_timeout",
                message: "Project reconcile timed out in background reminders refresh",
                fields: [
                    "project_id": mapping.projectID.uuidString,
                    "external_container_id": mapping.externalContainerID
                ]
            )
            Self.processReminderReconcileQueue(
                task: task,
                mappings: mappings,
                index: index + 1,
                reconcileUseCase: reconcileUseCase,
                externalRepository: externalRepository,
                failureCount: failureCount + 1
            )
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 55, execute: timeoutItem)

        reconcileUseCase.reconcileProject(projectID: mapping.projectID) { result in
            guard completionGate.claim() else { return }
            timeoutItem.cancel()
            guard task.isRunning else { return }

            switch result {
            case .success:
                externalRepository.upsertContainerMapping(
                    provider: mapping.provider,
                    projectID: mapping.projectID
                ) { existing in
                    var resolved = existing ?? mapping
                    resolved.lastSyncAt = Date()
                    resolved.syncEnabled = true
                    return resolved
                } completion: { _ in
                    Self.processReminderReconcileQueue(
                        task: task,
                        mappings: mappings,
                        index: index + 1,
                        reconcileUseCase: reconcileUseCase,
                        externalRepository: externalRepository,
                        failureCount: failureCount
                    )
                }
            case .failure(let error):
                logWarning(
                    event: "bg_reminders_project_failed",
                    message: "Project reconcile failed in background reminders refresh",
                    fields: [
                        "project_id": mapping.projectID.uuidString,
                        "external_container_id": mapping.externalContainerID,
                        "error": error.localizedDescription
                    ]
                )
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
                    Self.processReminderReconcileQueue(
                        task: task,
                        mappings: mappings,
                        index: index + 1,
                        reconcileUseCase: reconcileUseCase,
                        externalRepository: externalRepository,
                        failureCount: failureCount + 1
                    )
                }
            }
        }
    }
}
