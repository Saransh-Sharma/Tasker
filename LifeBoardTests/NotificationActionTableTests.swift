import LifeBoardDomain
import UserNotifications
import XCTest
@testable import LifeBoard

final class NotificationActionTableTests: XCTestCase {
    func testForegroundHonorsPassiveSilentAndAudibleDelivery() {
        let content = UNMutableNotificationContent()
        content.interruptionLevel = .passive
        content.sound = .default
        XCTAssertEqual(AppDelegate.foregroundPresentation(for: content), [.list])
        content.interruptionLevel = .active
        content.sound = nil
        XCTAssertEqual(AppDelegate.foregroundPresentation(for: content), [.list, .banner])
        content.sound = .default
        content.badge = 2
        XCTAssertEqual(AppDelegate.foregroundPresentation(for: content), [.list, .banner, .sound, .badge])
    }

    func testEveryCategoryHasItsActionsAndNoOpenOnlyAction() throws {
        let categories = Dictionary(uniqueKeysWithValues: NotificationCategories.all().map { ($0.identifier, $0) })
        func titles(_ category: NotificationReplyCategory) throws -> [String] {
            try XCTUnwrap(categories[category.identifier], category.identifier).actions.map(\.title)
        }
        let nine = try XCTUnwrap(Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()))
            .formatted(date: .omitted, time: .shortened)

        XCTAssertEqual(try titles(.task), ["Complete", "In 15 min", "In 1 hour", "Tomorrow \(nine)"])
        XCTAssertEqual(try titles(.habit), ["Done", "Later"])
        XCTAssertEqual(try titles(.habitWithSmall), ["Done", "Small", "Later"])
        XCTAssertEqual(try titles(.medication), ["Taken", "Skipped", "Snooze 15 min"])
        XCTAssertEqual(try titles(.focusEnd), ["+10 min", "Mark done"])
        XCTAssertEqual(try titles(.evening(moves: 2)), ["Move 2 to Tomorrow", "In 1 hour"])
        XCTAssertEqual(try titles(.evening(moves: 0)), ["In 1 hour"])

        for category in categories.values {
            XCTAssertFalse(category.actions.isEmpty, category.identifier)
            for action in category.actions {
                XCTAssertFalse(action.options.contains(.foreground), "\(action.title) opens the app")
                XCTAssertFalse(action.options.contains(.destructive), action.title)
                XCTAssertNotNil(NotificationReply(identifier: action.identifier), "\(action.title) does nothing")
            }
        }
        XCTAssertEqual(Set(NotificationReply.allCases.map(\.identifier)).count, NotificationReply.allCases.count)
    }

    func testMedicationContentHasNoName() {
        let medication = MedicationDefinitionValue(name: "Zolmitriptan", dosageText: "2.5 mg")
        let content = TrackReminderContent.medication(id: medication.id, dueAt: Date())

        XCTAssertEqual(content.title, "Medication")
        XCTAssertTrue(content.body.hasPrefix("Due "))
        XCTAssertEqual(content.categoryIdentifier, NotificationReplyCategory.medication.identifier)
        XCTAssertFalse("\(content.title) \(content.subtitle) \(content.body) \(content.userInfo)".contains(medication.name))
    }

    func testHabitBodyNamesTheSmallVersionAndNeverAStaleStreak() {
        let timed = HabitTargetConfig(target: .timed(seconds: 20 * 60), minimumTarget: .timed(seconds: 10 * 60))
        XCTAssertEqual(HabitReminderFacts.body(for: row(target: timed), isNextOnly: false), "20 min · small is 10 min")
        XCTAssertEqual(HabitReminderFacts.category(for: row(target: timed)), .habitWithSmall)

        XCTAssertEqual(HabitReminderFacts.body(for: row(streak: 12), isNextOnly: true), "12-day streak")
        XCTAssertEqual(HabitReminderFacts.body(for: row(streak: 12), isNextOnly: false), "Due today")
        XCTAssertEqual(HabitReminderFacts.category(for: row(streak: 12)), .habit)
    }

    func testFocusEndNamesTheTask() {
        XCTAssertEqual(FocusEndFacts.title("Draft budget"), "Draft budget")
        XCTAssertEqual(FocusEndFacts.title("Focus session"), "Focus")
        XCTAssertTrue(FocusEndFacts.body(duration: 25 * 60).hasSuffix(" done"))
    }

    func testTheEveningCountsTodayAndCarriesTheTasksItMoves() {
        let now = Date()
        let day = PlanningDay(date: now, timeZone: Calendar.current.timeZone, calendar: .current)
        var done = TaskDefinition(title: "Call", isComplete: true)
        done.dateCompleted = now
        let planned = TaskDefinition(title: "Write")
        var letGo = TaskDefinition(title: "Paint")
        letGo.dueDate = now
        let tasks = [done, planned, letGo]
        // Only the plan knows that one is for today and the other was let go.
        let plan = [
            PlanningTaskSummary(id: planned.id, title: "Write", metadata: .init(taskID: planned.id, planningDay: day)),
            PlanningTaskSummary(
                id: letGo.id, title: "Paint", dueDate: now,
                metadata: .init(taskID: letGo.id, unscheduledDisposition: .archived)
            )
        ]
        let read = expectation(description: "plan read")
        let left = LockedTestState<[UUID]?>(nil)
        EveningPlanReader(openTasks: { plan }, calendar: .current).left(in: tasks, on: now) {
            left.write($0)
            read.fulfill()
        }
        wait(for: [read], timeout: 2)
        let request = LocalNotificationRequest(
            id: "daily.nightly.20261229", kind: .nightlyRetrospective, title: "Close the day", body: "General",
            fireDate: now, route: .homeDone
        )

        let filled = EveningReminder.filledIn(request, tasks: tasks, left: left.read(), now: now, calendar: .current)
        XCTAssertEqual(filled.body, "1 done, 1 left")
        XCTAssertEqual(filled.categoryIdentifier, NotificationReplyCategory.evening(moves: 1).identifier)
        XCTAssertEqual(EveningReminder.taskIDs(in: filled.userInfo), [planned.id])
        let yesterday = now.addingTimeInterval(-86_400)
        XCTAssertEqual(EveningReminder.filledIn(request, tasks: tasks, left: [planned.id], now: yesterday, calendar: .current), request)
        XCTAssertEqual(EveningReminder.filledIn(request, tasks: tasks, left: nil, now: now, calendar: .current), request)
    }

    func testSnoozeDoesNotRepeatAnExpiredRelativeInterval() {
        let content = UNMutableNotificationContent()
        content.title = "Call"
        content.body = "Due in 15 min"
        content.categoryIdentifier = NotificationReplyCategory.task.identifier
        content.userInfo = [LocalNotificationRequest.UserInfoKey.kind: LocalNotificationKind.dueSoon.rawValue]
        let request = UNNotificationRequest(identifier: "task.dueSoon.1", content: content, trigger: nil)
        let repeatRequest = LaterReminder.request(repeating: request, deliveredAt: Date(), after: 3600)
        XCTAssertEqual(repeatRequest.content.title, content.title)
        XCTAssertEqual(repeatRequest.content.body, "")
        XCTAssertEqual(repeatRequest.content.categoryIdentifier, content.categoryIdentifier)
    }

    func testSnoozedAllDayReminderShowsTheDateWithoutAMidnightDeadline() {
        let content = UNMutableNotificationContent()
        content.title = "Renew"
        content.body = "Due today"
        let day = Calendar.current.startOfDay(for: Date())
        content.userInfo = [LaterReminder.dueKey: String(day.timeIntervalSince1970)]
        let request = UNNotificationRequest(identifier: "task.reminder.1", content: content, trigger: nil)
        XCTAssertEqual(LaterReminder.body(for: request), "Due \(day.formatted(date: .abbreviated, time: .omitted))")
    }

    func testSnoozingTwicePastMidnightPreservesTheOriginalTaskListAndDay() {
        let now = Date()
        let evening = Calendar.current.startOfDay(for: now).addingTimeInterval(-120)
        let id = UUID()
        let request = LocalNotificationRequest(id: "daily.nightly.1", kind: .nightlyRetrospective,
            title: "Close the day", body: "", fireDate: evening, route: .homeDone)
        var info = EveningReminder.filledIn(request, tasks: [], left: [id], now: evening, calendar: .current).userInfo
        info[LocalNotificationRequest.UserInfoKey.fireDateUnix] = String(evening.timeIntervalSince1970)
        var first = LaterReminder.carriedInfo(from: info, now: now)
        first[LocalNotificationRequest.UserInfoKey.fireDateUnix] = String(now.timeIntervalSince1970)
        let second = LaterReminder.carriedInfo(from: first, now: now)
        XCTAssertEqual(LaterReminder.about(second), evening)
        XCTAssertEqual(EveningReminder.taskIDs(in: second), [id])
    }

    func testAReconcileKeepsWhatWasPutOff() {
        let open = TaskDefinition(title: "Call")
        let done = TaskDefinition(title: "Write", isComplete: true)
        func isWanted(_ id: String, _ taskID: UUID? = nil, closed: Set<String> = []) -> Bool {
            LaterReminder.isStillWanted(id, taskID: taskID, tasks: [open, done], closedStamps: closed)
        }
        XCTAssertTrue(isWanted("task.snooze.task.reminder.\(open.id.uuidString).1", open.id))
        XCTAssertFalse(isWanted("task.snooze.task.reminder.\(done.id.uuidString).1", done.id))
        XCTAssertTrue(isWanted("task.snooze.lifeboard.medication.a.daily"))
        XCTAssertTrue(isWanted("task.snooze.daily.nightly.20261229.1"))
        XCTAssertFalse(isWanted("task.snooze.daily.nightly.20261229.1", closed: ["20261229"]))
        XCTAssertFalse(isWanted("task.reminder.\(open.id.uuidString)", open.id))
    }

    private func row(streak: Int = 0, target: HabitTargetConfig? = nil) -> HabitLibraryRow {
        HabitLibraryRow(
            habitID: UUID(), title: "Read", kind: .positive, trackingMode: .dailyCheckIn,
            lifeAreaID: nil, lifeAreaName: "Mind", isPaused: false, isArchived: false,
            currentStreak: streak, bestStreak: streak, targetConfig: target
        )
    }
}
