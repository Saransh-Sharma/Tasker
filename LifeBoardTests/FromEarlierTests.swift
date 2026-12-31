import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class FromEarlierTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 14))! }

    private struct Case {
        var name: String
        var planned: Int?
        var due: Int?
        var start: Int?
        var disposition: UnscheduledDisposition = .inbox
        var availability: TaskAvailability = .actionable
        let expected: Bool
    }

    /// Each row is one that at least one of the five earlier rules got wrong.
    func testEverySurfaceAgrees() {
        let cases = [
            Case(name: "due yesterday", due: -1, expected: true),
            Case(name: "due 13 days ago, under Rescue's old floor", due: -13, expected: true),
            Case(name: "due 20 days ago", due: -20, expected: true),
            Case(name: "due earlier today", due: 0, expected: false),
            Case(name: "due tomorrow", due: 1, expected: false),
            Case(name: "no day at all", expected: false),
            Case(name: "planned yesterday, no deadline", planned: -1, expected: true),
            Case(name: "planned yesterday, due next week", planned: -1, due: 7, expected: true),
            Case(name: "planned yesterday, due today", planned: -1, due: 0, expected: true),
            Case(name: "due last week, planned today", planned: 0, due: -7, expected: false),
            Case(name: "due last week, moved to tomorrow", planned: 1, due: -7, expected: false),
            Case(name: "had a time yesterday", start: -1, expected: true),
            Case(name: "due last week, timed for today", due: -7, start: 0, expected: false),
            Case(name: "someday", due: -7, disposition: .someday, expected: false),
            Case(name: "let go", due: -7, disposition: .archived, expected: false),
            Case(name: "reference", due: -7, disposition: .reference, expected: false),
            Case(name: "waiting", due: -7, availability: .waiting, expected: false),
            Case(name: "paused", planned: -2, availability: .paused, expected: false),
        ]
        for item in cases {
            let plan = summary(item)
            let agenda = HomeTaskAgendaProjection.build(tasks: [plan], selectedDate: now, now: now, calendar: calendar)
            XCTAssertEqual(FromEarlier.count([plan], now: now, calendar: calendar) == 1, item.expected, "Home and Plan: \(item.name)")
            XCTAssertEqual(agenda.overdueTasks.isEmpty == false, item.expected, "Home's list: \(item.name)")
            XCTAssertFalse(item.expected && agenda.dueTasks.isEmpty == false, "Listed twice: \(item.name)")
            XCTAssertEqual(
                FromEarlier.includes(stored(plan), plan: plan.metadata, now: now, calendar: calendar), item.expected,
                "Widget and Rescue: \(item.name)"
            )
        }
    }

    func testDoneTasksAndStepsAreNeverFromEarlier() {
        var done = TaskDefinition(title: "Done", dueDate: day(-3), isComplete: true)
        XCTAssertFalse(FromEarlier.includes(done, plan: nil, now: now, calendar: calendar))
        done.isComplete = false
        XCTAssertTrue(FromEarlier.includes(done, plan: nil, now: now, calendar: calendar))
        done.parentTaskID = UUID()
        XCTAssertFalse(FromEarlier.includes(done, plan: nil, now: now, calendar: calendar))
    }

    func testRescueKeepsWhatItWasHandedHoweverRecent() {
        let recent = TaskDefinition(title: "Yesterday", dueDate: day(-1))
        XCTAssertTrue(OverdueRescueEligibilityPolicy.isStaleOverdueTask(recent, referenceDate: now, calendar: calendar))
        let finished = TaskDefinition(title: "Finished since", dueDate: day(-30), isComplete: true)
        XCTAssertFalse(OverdueRescueEligibilityPolicy.isStaleOverdueTask(finished, referenceDate: now, calendar: calendar))
    }

    private func summary(_ item: Case) -> PlanningTaskSummary {
        let id = UUID()
        return .init(
            id: id, title: item.name, dueDate: item.due.map(day),
            metadata: .init(
                taskID: id,
                planningDay: item.planned.map { PlanningDay(date: day($0), timeZone: calendar.timeZone, calendar: calendar) },
                availability: item.availability, unscheduledDisposition: item.disposition
            ),
            scheduledStartAt: item.start.map(day)
        )
    }

    private func stored(_ plan: PlanningTaskSummary) -> TaskDefinition {
        TaskDefinition(id: plan.id, title: plan.title, dueDate: plan.dueDate, scheduledStartAt: plan.scheduledStartAt)
    }

    /// Nine in the morning, so "earlier today" is before `now`.
    private func day(_ offset: Int) -> Date {
        let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: now)!
        return calendar.date(byAdding: .day, value: offset, to: morning)!
    }
}
