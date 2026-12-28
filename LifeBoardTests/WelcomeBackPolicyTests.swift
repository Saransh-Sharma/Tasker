import XCTest
@testable import LifeBoard

final class WelcomeBackPolicyTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 9))! }

    func testAWeekAwayIsWelcomedOnceThatDay() throws {
        let suite = "WelcomeBackPolicyTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func visit(_ days: Int) -> Bool {
            WelcomeBackPolicy.recordVisit(now: day(days), defaults: defaults, calendar: calendar)
        }

        XCTAssertFalse(visit(0), "A first visit is not a return")
        XCTAssertFalse(visit(6))
        XCTAssertTrue(visit(13))
        XCTAssertTrue(visit(13), "Still there if the app is reopened that day")
        WelcomeBackPolicy.dismiss(defaults: defaults)
        XCTAssertFalse(visit(13))
        XCTAssertFalse(visit(14))
    }

    func testOnlyTasksWhoseDayIsGoneAreSetAside() {
        let tasks = [
            task("Old deadline", due: -10),
            task("Old plan", planned: -5),
            task("Just past", due: -1),
            task("Due soon, planned long ago", due: 2, planned: -9),
            task("Old deadline, planned today", due: -10, planned: 0),
            task("Must do", due: -10, level: .mustDo),
            task("No day"),
            task("Already set aside", due: -10, disposition: .someday),
        ]
        XCTAssertEqual(
            WelcomeBackPolicy.olderTasks(in: tasks, now: now, calendar: calendar).map(\.title),
            ["Old deadline", "Old plan"]
        )
    }

    func testStartsWithTheShortestTask() {
        let tasks = [task("Long", minutes: 60), task("Unknown"), task("Short", minutes: 5)]
        XCTAssertEqual(WelcomeBackPolicy.smallStep(in: tasks)?.title, "Short")
        XCTAssertNil(WelcomeBackPolicy.smallStep(in: []))
    }

    private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: now)! }

    private func task(
        _ title: String, due: Int? = nil, planned: Int? = nil, minutes: Double? = nil,
        level: TaskCommitmentLevel = .standard, disposition: UnscheduledDisposition = .inbox
    ) -> PlanningTaskSummary {
        let id = UUID()
        return PlanningTaskSummary(
            id: id, title: title, dueDate: due.map(day), estimatedDuration: minutes.map { $0 * 60 },
            metadata: PlanningTaskMetadata(
                taskID: id,
                planningDay: planned.map { PlanningDay(date: day($0), timeZone: calendar.timeZone, calendar: calendar) },
                commitmentLevel: level, unscheduledDisposition: disposition
            )
        )
    }

    func testTasksSetAsideAreNotLateOnWidgets() {
        let late = TaskDefinition(title: "Late", dueDate: day(-9)), aside = TaskDefinition(title: "Aside", dueDate: day(-9))
        let ahead = TaskDefinition(title: "Aside, due later", dueDate: day(4))
        let left = SetAsideTasks.removing(from: [late, aside, ahead], setAside: [aside.id, ahead.id], now: now, calendar: calendar)
        XCTAssertEqual(left.map(\.title), ["Late", "Aside, due later"])
    }
}
