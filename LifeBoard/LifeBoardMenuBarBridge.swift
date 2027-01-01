#if targetEnvironment(macCatalyst)
import CoreData
import UIKit

/// AppKit owns the status item and its popover. Keep the only copy of the
/// repositories, navigation and write policy here, in the Catalyst process.
/// The embedded bundle exchanges Foundation values with us on the main actor.
@MainActor
final class LifeBoardMenuBarBridge: NSObject {
    static let shared = LifeBoardMenuBarBridge()
    private let preference = "LifeBoard.mac.showMenuBar"
    private var controller: NSObject?
    private var read: Task<Void, Never>?
    private var pendingRoute: String?
    private var rows: [[String: String]] = []
    private var count = 0
    private var focus = ""
    private var loaded = false
    private var readError = ""
    private var saving = false
    private var saved = ""
    private var saveError = ""
    private var receipt = 0
    private var generation = 0

    private var app: AppDelegate? { UIApplication.shared.delegate as? AppDelegate }
    private var enabled: Bool {
        UserDefaults.standard.object(forKey: preference) as? Bool ?? true
    }
    private var ready: Bool {
        guard UIApplication.shared.isProtectedDataAvailable, case .ready = app?.appRuntime.state else { return false }
        return true
    }

    func start() {
        let args = ProcessInfo.processInfo.arguments
        if !args.contains("-LIFEBOARD_MENU_TEST"),
           AppDelegate.isRunningTests || args.contains("-UI_TESTING") || args.contains(where: { $0.hasPrefix("-LIFEBOARD_REVIEW=") }) {
            return
        }
        let center = NotificationCenter.default
        center.addObserver(forName: UserDefaults.didChangeNotification, object: UserDefaults.standard, queue: nil) { [weak self] _ in
            Task { @MainActor in self?.updateInstallation() }
        }
        for name in [Notification.Name.lifeboardPersistentBootstrapStateDidChange,
                     UIApplication.protectedDataWillBecomeUnavailableNotification,
                     UIApplication.protectedDataDidBecomeAvailableNotification] {
            center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor in
                    self?.invalidate()
                    self?.refresh()
                }
            }
        }
        for name in [Notification.Name.homeTaskMutation, .NSCalendarDayChanged,
                     .NSPersistentStoreRemoteChange, UIApplication.significantTimeChangeNotification,
                     UIApplication.didBecomeActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        // Inspect the changed IDs on the saving queue. Never move managed objects across queues.
        center.addObserver(forName: .NSManagedObjectContextDidSaveObjectIDs, object: nil, queue: nil) { [weak self] note in
            let changes = [NSInsertedObjectIDsKey, NSUpdatedObjectIDsKey, NSDeletedObjectIDsKey]
            guard changes.contains(where: { key in
                (note.userInfo?[key] as? Set<NSManagedObjectID>)?.contains(where: {
                    ["TaskDefinition", "FocusSession", "TaskDependency", "PlanningMutationReceipt"].contains($0.entity.name ?? "")
                }) == true
            }) else { return }
            Task { @MainActor in self?.refresh() }
        }
        updateInstallation()
    }

    private func updateInstallation() {
        guard enabled else {
            guard controller != nil else { return }
            controller?.perform(NSSelectorFromString("removeMenu"))
            controller = nil
            pendingRoute = nil
            invalidate()
            return
        }
        guard controller == nil,
              let url = Bundle.main.builtInPlugInsURL?.appendingPathComponent("LifeBoardMenuBar.bundle"),
              let type = Bundle(url: url)?.principalClass as? NSObject.Type else { return }
        let item = type.init()
        let install = NSSelectorFromString("installWithHost:")
        guard item.responds(to: install) else { return }
        controller = item
        item.perform(install, with: self)
        refresh()
    }

    private func invalidate() {
        generation &+= 1
        read?.cancel()
        rows = []
        count = 0
        focus = ""
        loaded = false
        readError = ""
        saved = ""
        saveError = ""
        redraw()
    }

    private func redraw() {
        controller?.perform(NSSelectorFromString("refreshMenu"))
    }

    /// The popover never waits on a database read. Task text stays in memory.
    @objc func menuSnapshot() -> NSDictionary {
        guard ready, controller != nil, enabled else { return ["locked": true] }
        return ["tasks": rows, "count": count, "focus": focus, "locked": false,
                "loading": !loaded, "saving": saving, "receipt": receipt,
                "saved": saved, "error": saveError.isEmpty ? readError : saveError]
    }

    private func refresh() {
        guard controller != nil, ready, let container = app?.persistentContainer else { return }
        read?.cancel()
        read = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(120))
                let repository = CoreDataPlanningRepository(container: container)
                let open = try await repository.fetchPlanningTasks(includeCompleted: false)
                let session = try await repository.activeSession()
                try Task.checkCancellation()
                guard let self, self.ready else { return }
                let now = HomeReferenceClock.now
                let today = HomeTaskAgendaProjection.build(tasks: open, selectedDate: now, now: now).dueTasks
                self.count = today.count
                self.rows = today.prefix(5).map { task in
                    let time = task.scheduledStartAt.flatMap { start in
                        Calendar.current.isDate(start, inSameDayAs: now) ? start.formatted(date: .omitted, time: .shortened) : nil
                    }
                    return ["id": task.id.uuidString, "title": task.title, "time": time ?? ""]
                }
                self.focus = session.map {
                    $0.state == .paused ? String(localized: "Focus paused") : String(localized: "In focus")
                } ?? ""
                self.readError = ""
                self.loaded = true
                self.redraw()
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.readError = String(localized: "Couldn’t refresh today.")
                self.loaded = true
                self.redraw()
            }
        }
    }

    @objc func menuAction(_ action: String) {
        guard controller != nil, enabled else { return }
        switch action {
        case "hide":
            UserDefaults.standard.set(false, forKey: preference)
            updateInstallation()
        case "refresh": refresh()
        case let value where value.hasPrefix("add:"):
            add(String(value.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines))
        default:
            open(action)
        }
    }

    private func add(_ title: String) {
        guard !saving, !title.isEmpty else { return }
        saved = ""
        guard ready, !AppDelegate.isWriteClosed, case let .ready(graph) = app?.appRuntime.state else {
            saveError = String(localized: "Open LifeBoard to check your workspace.")
            redraw()
            return
        }
        let coordinator = graph.useCases.coordinator
        let service = InboxTaskCaptureService(projectRepository: coordinator.projectRepository,
                                             createTaskDefinitionUseCase: coordinator.createTaskDefinition)
        let start = generation
        saving = true
        saveError = ""
        redraw()
        Task {
            defer {
                saving = false
                redraw()
                refresh()
            }
            do {
                _ = try await service.createTask(title: title, details: nil)
                guard generation == start else { return }
                receipt &+= 1
                saved = String(localized: "Added to Inbox")
            } catch {
                guard generation == start else { return }
                saveError = String(localized: "Couldn’t add task. Try again.")
            }
        }
    }

    /// Reuse the key window. Closing the last window leaves the status item
    /// available, so deliver the next command after its replacement attaches.
    private func open(_ action: String) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.delegate is SceneDelegate }
        let scene = scenes.first(where: { $0.windows.contains(where: \.isKeyWindow) })
            ?? scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        if let scene, let delegate = scene.delegate as? SceneDelegate {
            if scene.activationState != .foregroundActive {
                UIApplication.shared.activateSceneSession(for: .init(session: scene.session))
            }
            route(action, to: delegate)
        } else {
            let needsWindow = pendingRoute == nil
            pendingRoute = action
            if needsWindow {
                UIApplication.shared.activateSceneSession(for: .init()) { [weak self] _ in
                    self?.pendingRoute = nil
                }
            }
        }
    }

    func windowReady(_ delegate: SceneDelegate) {
        guard let pendingRoute, enabled else { return }
        self.pendingRoute = nil
        route(pendingRoute, to: delegate)
    }

    private func route(_ command: String, to scene: SceneDelegate) {
        guard ready, enabled else { return }
        if scene.deferWhileOnboardingCovers({ [weak scene, weak self] in
            if let scene { self?.route(command, to: scene) }
        }) { return }
        guard scene.acceptsAppCommands else { return }
        let router = scene.foundationCoordinator.router
        switch command {
        case "home", "plan", "track", "journal":
            guard let root = Destination(rawValue: command) else { return }
            router.popToRoot(in: root)
            router.select(root)
        case "capture":
            router.captureRouter.request(kind: .task, source: .shell)
        case "focus":
            router.openLeaf(.focusSession(nil), in: .plan)
        case let value where value.hasPrefix("task:"):
            guard let id = UUID(uuidString: String(value.dropFirst(5))) else { return }
            RecordRouteResolver.open(.init(kind: .task, recordID: id, title: "Task"), with: router)
        default: break
        }
    }
}
#endif
