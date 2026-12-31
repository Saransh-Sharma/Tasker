import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// "Close the day" says how today went. Later nights are scheduled days ahead,
/// so they say no number.
@MainActor
final class EveningNotificationBodyTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func at(_ hour: Int, day: Int = 24) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 2, day: day, hour: hour))!
    }

    func testTodayHasCountsTomorrowDoesNot() throws {
        let titles = ["Pay rent", "Call bank", "Write spec", "Draft update", "Review deck", "Ship", "Pack"]
        var tasks = titles.map { TaskDefinition(title: $0) }
        for index in tasks.indices {
            tasks[index].dueDate = at(18)
            guard index < 5 else { continue }
            tasks[index].isComplete = true
            tasks[index].dateCompleted = at(11)
        }
        var tomorrow = TaskDefinition(title: "Book flight")
        tomorrow.dueDate = at(18, day: 25)
        let repository = InMemoryTaskDefinitionRepositoryStub(seed: tasks + [tomorrow])
        let service = RecordingReminderService()
        let suite = "EveningNotificationBodyTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = at(12)
        let orchestrator = TaskNotificationOrchestrator(
            taskRepository: repository,
            notificationService: service,
            preferencesStore: NotificationPreferencesStore(defaults: defaults),
            calendar: calendar,
            now: { now },
            dayLoopClosureLog: DayLoopClosureLog(defaults: defaults)
        )

        reconcile(orchestrator, service)
        let today = try XCTUnwrap(service.bodies["daily.nightly.20260224"])
        XCTAssertEqual(today, "5 done, 2 left")
        XCTAssertLessThanOrEqual(today.split(separator: " ").count, 12)
        let later = try XCTUnwrap(service.bodies["daily.nightly.20260225"])
        XCTAssertNil(later.rangeOfCharacter(from: .decimalDigits))

        // One more done: the pending notification is written again.
        tasks[5].isComplete = true
        tasks[5].dateCompleted = now
        repository.byID[tasks[5].id] = tasks[5]
        reconcile(orchestrator, service)
        XCTAssertEqual(service.bodies["daily.nightly.20260224"], "6 done, 1 left")
    }

    /// The morning's line is written again when the plan changes.
    func testMorningBodyFollowsThePlan() throws {
        var first = TaskDefinition(title: "Pay rent", estimatedDuration: 80 * 60)
        first.dueDate = at(18)
        let repository = InMemoryTaskDefinitionRepositoryStub(seed: [first])
        let service = RecordingReminderService()
        let suite = "EveningNotificationBodyTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = at(6)
        let orchestrator = TaskNotificationOrchestrator(
            taskRepository: repository,
            notificationService: service,
            preferencesStore: NotificationPreferencesStore(defaults: defaults),
            calendar: calendar,
            now: { now },
            dayLoopClosureLog: DayLoopClosureLog(defaults: defaults)
        )

        reconcile(orchestrator, service)
        XCTAssertEqual(service.bodies["daily.morning.20260224"], "1 planned · 1h 20m")

        var second = TaskDefinition(title: "Call bank")
        second.dueDate = at(17)
        repository.byID[second.id] = second
        reconcile(orchestrator, service)
        XCTAssertEqual(service.bodies["daily.morning.20260224"], "2 planned · 1h 20m")

        for id in [first.id, second.id] { repository.byID[id]?.isComplete = true }
        reconcile(orchestrator, service)
        XCTAssertNil(service.bodies["daily.morning.20260224"])
    }

    private func reconcile(_ orchestrator: TaskNotificationOrchestrator, _ service: RecordingReminderService) {
        let finished = expectation(description: "reconciled")
        service.didReconcile = { finished.fulfill() }
        orchestrator.reconcile(reason: "test")
        wait(for: [finished], timeout: 2)
        service.didReconcile = nil
        // The orchestrator closes its pass on the next turn of the main queue.
        let settled = expectation(description: "settled")
        DispatchQueue.main.async { settled.fulfill() }
        wait(for: [settled], timeout: 2)
    }
}

/// Keeps what is pending, as the system would.
private final class RecordingReminderService: NotificationServiceProtocol {
    var didReconcile: (() -> Void)?
    private var requests: [String: LocalNotificationRequest] = [:]
    var bodies: [String: String] { requests.mapValues(\.body) }

    func schedule(request: LocalNotificationRequest) { requests[request.id] = request }
    func cancel(ids: [String]) { ids.forEach { requests[$0] = nil } }

    func pendingRequests(completion: @escaping @Sendable ([PendingNotificationRequest]) -> Void) {
        completion(requests.values.map {
            PendingNotificationRequest(
                id: $0.id, fireDate: $0.fireDate, kind: $0.kind, title: $0.title, body: $0.body,
                categoryIdentifier: $0.categoryIdentifier, routePayload: $0.route.payload, taskID: $0.taskID
            )
        })
        didReconcile?()
    }

    func scheduleTaskReminder(taskId: UUID, taskName: String, at date: Date) {}
    func cancelTaskReminder(taskId: UUID) {}
    func cancelAllReminders() {}
    func send(_ notification: CollaborationNotification) {}
    func requestPermission(completion: @escaping @Sendable (Bool) -> Void) { completion(true) }
    func checkAuthorizationStatus(completion: @escaping @Sendable (Bool) -> Void) { completion(true) }
    func fetchAuthorizationStatus(completion: @escaping @Sendable (NotificationAuthorizationStatus) -> Void) {
        completion(.authorized)
    }
}
