import Foundation

extension IntentCapture {
    /// Over the store the running app has open, so its screens see the change.
    /// The system gives an intent about half a minute.
    static func whenReady(timeout: Duration = .seconds(10)) async -> IntentCapture {
        let queue = InboxCaptureQueueAccess()
        guard await AppDelegate.readyWritableContainer(timeout: timeout) != nil else {
            return IntentCapture(store: nil, queue: queue)
        }
        let root = CompositionRoot.shared
        guard root.isConfiguredForRuntime, let tasks = root.taskDefinitionRepository,
              let projects = root.projectRepository, let useCases = root.useCaseCoordinator else {
            return IntentCapture(store: nil, queue: queue)
        }
        return IntentCapture(
            store: Store(
                tasks: tasks,
                projects: projects,
                manageTags: useCases.manageTags,
                createTask: useCases.createTaskDefinition,
                deleteTask: useCases.deleteTaskDefinition
            ),
            queue: queue
        )
    }
}

extension ShortcutNext {
    /// Use the app's running stores, selection and calendar boundary. No
    /// headless bootstrap, queued command or request for extra permissions.
    @MainActor
    static func read() async throws -> ShortcutNext {
        guard let container = await AppDelegate.readyWritableContainer(),
              CompositionRoot.shared.isConfiguredForRuntime,
              let coordinator = CompositionRoot.shared.useCaseCoordinator else {
            throw ShortcutRuntimeError.unavailable
        }
        let source = BriefingSource(
            coordinator: coordinator, planning: CoreDataPlanningRepository(container: container),
            moods: CoreDataLifeBoardPhaseIIRepository(container: container), friction: nil
        )
        let current = try await source.current(now: Date())
        return ShortcutNext(current)
    }
}
