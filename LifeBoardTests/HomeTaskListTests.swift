import LifeBoardDomain
import SwiftUI
import XCTest
@testable import LifeBoard

@MainActor
final class HomeTaskListTests: XCTestCase {
    private let calendar = Calendar.current
    private var today: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 9))! }

    func testNowTaskIsNotRepeated() {
        let tasks = ["Draft update", "Archive brief", "Email launch notes"].map { task($0) }
        let agenda = HomeTaskAgendaProjection(selectedDate: today, overdueTasks: [], dueTasks: tasks)
        XCTAssertEqual(titles(agenda, now: tasks[0].id), ["Archive brief", "Email launch notes"])
        XCTAssertEqual(titles(agenda, now: nil), tasks.map(\.title), "Nothing is hidden without a Now card")

        let tomorrow = HomeTaskAgendaProjection(
            selectedDate: calendar.date(byAdding: .day, value: 1, to: today)!, overdueTasks: [], dueTasks: tasks
        )
        XCTAssertEqual(titles(tomorrow, now: tasks[0].id).count, 3, "Another day lists all of its own tasks")
    }

    func testWorkFromEarlierIsNotInTheList() {
        let late = task("Late"), due = task("Due")
        let agenda = HomeTaskAgendaProjection(selectedDate: today, overdueTasks: [late], dueTasks: [due])
        XCTAssertEqual(titles(agenda, now: nil), ["Due"])
    }

    func testOnlyAVisibleNowCardTakesItsTask() {
        let item = task("Draft update")
        let now = HomeNow(
            choice: .task(.init(item)),
            hero: .init(id: "focus", priority: .generalFocus, title: item.title, primaryActionTitle: "Start",
                        sourceID: item.id, generatedAt: today)
        )
        let presentation = HomeNowPresentation(hero: now.hero, candidates: [], lowEnergy: false)
        func context(_ stage: DayLoopStage) -> HomeNowCardContext {
            .init(now: now, presentation: presentation, isShown: presentation.isShown(at: stage, usesSpine: true))
        }
        XCTAssertEqual(context(.act).taskID, item.id)
        XCTAssertEqual(context(.close).taskID, item.id)
        XCTAssertNil(context(.rest).taskID, "With the day closed the list is the only place left")
        XCTAssertNil(context(.repair).taskID)
    }

    func testExpansionSaysHowManyAreHidden() {
        XCTAssertEqual(HomeTasksCardContent<EmptyView>.expansionTitle(isExpanded: false, hiddenCount: 8), "Show 8 more")
        XCTAssertEqual(HomeTasksCardContent<EmptyView>.expansionTitle(isExpanded: true, hiddenCount: 8), "Show less")
    }

    private func titles(_ agenda: HomeTaskAgendaProjection, now: UUID?) -> [String] {
        HomeTaskList.rows(in: agenda, nowTaskID: now, today: today, calendar: calendar).map(\.title)
    }

    private func task(_ title: String) -> PlanningTaskSummary {
        let id = UUID()
        return .init(id: id, title: title, dueDate: today, metadata: .init(taskID: id))
    }
}
