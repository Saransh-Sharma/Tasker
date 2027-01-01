import UserNotifications
import XCTest
@testable import LifeBoard

final class NotificationBudgetTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let hour: TimeInterval = 3_600
    private let day: TimeInterval = 86_400

    // MARK: Planner

    func testKeepsSixtyByPriority() {
        let trackers = (0..<20).map { budget("tracker.\($0)", .trackers, after: 3 * day) }
        let tasks = (0..<30).map { budget("task.\($0)", .tasks, after: 5 * day) }
        let medication = (0..<20).map { budget("medication.\($0)", .medication, after: 6 * day) }
        let requests = trackers + tasks + medication

        let plan = NotificationBudgetPlanner.plan(requests: requests, now: now)

        XCTAssertEqual(plan.keep.count, 60)
        XCTAssertEqual(plan.keep.filter { $0.owner == .medication }.count, 20)
        XCTAssertEqual(plan.keep.filter { $0.owner == .tasks }.count, 30)
        XCTAssertEqual(plan.drop.map(\.owner), Array(repeating: .trackers, count: 10))

        let reversed = NotificationBudgetPlanner.plan(requests: requests.reversed(), now: now)
        XCTAssertEqual(plan.keep, reversed.keep)
        XCTAssertEqual(plan.drop, reversed.drop)
    }

    func testSoonBeatsLaterAcrossOwners() {
        let requests = [
            budget("medication", .medication, after: 7 * day),
            budget("task", .tasks, after: 2 * day),
            budget("tracker.today", .trackers, after: 5 * hour),
            budget("weekly.next", .weekly, after: hour / 2)
        ]

        let ranked = NotificationBudgetPlanner.plan(requests: requests, now: now).keep.map(\.id)
        XCTAssertEqual(ranked, ["weekly.next", "medication", "tracker.today", "task"])

        let tight = NotificationBudgetPlanner.plan(requests: requests, now: now, limit: 1)
        XCTAssertEqual(tight.keep.map(\.id), ["weekly.next"])
    }

    func testRepeatingCountsOnce() {
        let daily = budget("habit.daily", .habits, after: hour, repeats: true)
        let task = budget("task", .tasks, after: 3 * day)

        let plan = NotificationBudgetPlanner.plan(requests: [daily, daily, task], now: now, limit: 2)

        XCTAssertEqual(plan.keep.map(\.id), ["habit.daily", "task"])
        XCTAssertTrue(plan.drop.isEmpty)
    }

    func testEveryKnownPrefixHasItsOwner() {
        let expected: [String: NotificationOwner] = [
            "task.reminder.1": .tasks, "task.dueSoon.1": .tasks, "task.overdue.digest.1": .tasks,
            "task.snooze.task.reminder.1.2": .tasks, "task.snooze.daily.morning.1.2": .rituals,
            "daily.morning.1": .rituals, "daily.nightly.1": .rituals, "daily.reflection.1": .rituals,
            "lifeboard.habit.1.daily": .habits, "lifeboard.medication.dose.1": .medication,
            "lifeboard.tracker.1.2": .trackers, "lifeboard.focus.fallback.phase.1.0": .focus,
            "fasting.reminder.1.60": .fasting, "unknown": .other
        ]
        for (identifier, owner) in expected {
            XCTAssertEqual(NotificationOwner(identifier: identifier), owner, identifier)
        }
    }

    // MARK: Gate

    func testReturningToAppPrunesExpiredAndAlreadyPendingDeferrals() async {
        let live = "task.reminder.live"
        let center = FakeGateCenter([notification(live, after: hour)])
        let saved = SavedRequests()
        saved.value = [budget("task.reminder.expired", .tasks, after: -hour), budget(live, .tasks, after: day)]
        let gate = makeGate(center, store: .init(load: { saved.value }, save: { saved.value = $0 }))
        await gate.appDidBecomeActive()
        let remaining = await gate.deferredRequests
        XCTAssertTrue(remaining.isEmpty)
        XCTAssertTrue(saved.value.isEmpty)
        XCTAssertEqual(center.ids, [live])
    }

    func testDeferredReturnWhenRoomAppears() async {
        let center = FakeGateCenter()
        let source = RefillSource()
        let gate = makeGate(center, limit: 2, refills: [.trackers: { await source.refill() }])
        let trackerID = "lifeboard.tracker.a.1"
        let tracker = notification(trackerID, after: 3 * day)
        await source.set {
            await gate.replace(owner: .trackers, ids: [trackerID], with: [tracker])
        }

        await gate.replace(owner: .tasks, with: [
            notification("task.reminder.1", after: 2 * day),
            notification("task.reminder.2", after: 2 * day)
        ])
        await gate.replace(owner: .trackers, with: [tracker])
        XCTAssertEqual(center.ids, ["task.reminder.1", "task.reminder.2"])
        let deferred = await gate.deferredRequests.map(\.id)
        XCTAssertEqual(deferred, [trackerID])

        await gate.remove(owner: .tasks, ids: ["task.reminder.1"])

        XCTAssertEqual(center.ids, [trackerID, "task.reminder.2"])
        let remaining = await gate.deferredRequests
        XCTAssertTrue(remaining.isEmpty)
        let refillCount = await source.count
        XCTAssertEqual(refillCount, 1)
    }

    func testDeferredIsKeptWhenItsOwnerIsNotReady() async {
        let center = FakeGateCenter()
        let gate = makeGate(center, limit: 1, refills: [.trackers: { false }])
        await gate.replace(owner: .tasks, with: [notification("task.reminder.1", after: 2 * day)])
        await gate.replace(owner: .trackers, with: [notification("lifeboard.tracker.a.1", after: 3 * day)])

        await gate.cancelAll(owner: .tasks)

        let deferred = await gate.deferredRequests.map(\.id)
        XCTAssertEqual(deferred, ["lifeboard.tracker.a.1"])
    }

    func testReplaceTouchesOnlyItsOwner() async {
        let center = FakeGateCenter([
            notification("lifeboard.habit.a.daily", after: day),
            notification("lifeboard.medication.a.1", after: day),
            notification("task.reminder.old", after: day)
        ])
        let gate = makeGate(center)

        await gate.replace(owner: .tasks, with: [notification("task.reminder.new", after: day)])
        XCTAssertEqual(
            center.ids,
            ["lifeboard.habit.a.daily", "lifeboard.medication.a.1", "task.reminder.new"]
        )

        await gate.remove(owner: .tasks, ids: ["lifeboard.habit.a.daily"])
        await gate.cancelAll(owner: .tasks)
        XCTAssertEqual(center.ids, ["lifeboard.habit.a.daily", "lifeboard.medication.a.1"])
    }

    func testNoTextIsStoredForDeferredRequests() async throws {
        let center = FakeGateCenter()
        let saved = SavedRequests()
        let store = NotificationDeferralStore(load: { [] }, save: { saved.value = $0 })
        let gate = makeGate(center, limit: 1, store: store)

        await gate.replace(owner: .tasks, with: [
            notification("task.reminder.1", after: 2 * day, title: "Private title", body: "Private body"),
            notification("task.reminder.2", after: 3 * day, title: "Private title", body: "Private body")
        ])

        XCTAssertEqual(saved.value.map(\.id), ["task.reminder.2"])
        XCTAssertEqual(saved.value.first?.fireDate, now.addingTimeInterval(3 * day))
        let data = try JSONEncoder().encode(saved.value)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(text.contains("Private"))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(object.first.map { Set($0.keys) }, ["id", "owner", "fireDate", "repeats"])
    }

    func testSubmittedChangesApplyInOrder() async {
        let center = FakeGateCenter()
        let gate = makeGate(center)
        gate.submit(notification("task.reminder.1", after: day).request, owner: .tasks)
        gate.submit(notification("task.reminder.2", after: day).request, owner: .tasks)
        gate.submitRemoval(ids: ["task.reminder.1"])
        gate.submit(notification("task.snooze.1", after: hour).request, owner: .tasks, immediately: true)
        XCTAssertTrue(center.ids.contains("task.snooze.1"))

        await gate.appDidBecomeActive()

        XCTAssertEqual(center.ids, ["task.reminder.2", "task.snooze.1"])
        XCTAssertEqual(center.addCount(of: "task.snooze.1"), 1)
    }

    // MARK: Helpers

    private func budget(
        _ id: String,
        _ owner: NotificationOwner,
        after delay: TimeInterval,
        repeats: Bool = false
    ) -> NotificationBudgetRequest {
        .init(id: id, owner: owner, fireDate: now.addingTimeInterval(delay), repeats: repeats)
    }

    private func notification(
        _ id: String,
        after delay: TimeInterval,
        title: String = "",
        body: String = ""
    ) -> GatedNotification {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        return GatedNotification(
            identifier: id,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        )
    }

    private func makeGate(
        _ center: FakeGateCenter,
        limit: Int = NotificationBudgetPlanner.limit,
        store: NotificationDeferralStore = .none,
        refills: [NotificationOwner: NotificationGate.Refill] = [:]
    ) -> NotificationGate {
        let now = now
        return NotificationGate(center: center, store: store, limit: limit, now: { now }, refills: refills)
    }
}

private actor RefillSource {
    private var schedule: (@Sendable () async -> Void)?
    private(set) var count = 0

    func set(_ schedule: @escaping @Sendable () async -> Void) {
        self.schedule = schedule
    }

    func refill() async -> Bool {
        count += 1
        await schedule?()
        return true
    }
}

private final class SavedRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [NotificationBudgetRequest] = []

    var value: [NotificationBudgetRequest] {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
