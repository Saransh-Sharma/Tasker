import XCTest
@testable import LifeBoard

/// Plan on iPad: when a second pane fits, what it holds, and what the keyboard
/// moves.
final class PlanPaneLayoutTests: XCTestCase {
    @MainActor
    func testExpandWaitsForSavedCurrentEdition() async {
        let selection = PlanPaneSelection()
        let task = UUID(), next = UUID()
        selection.open(task)
        let failed = await selection.closeAfterSaving(task) { false }
        XCTAssertFalse(failed)
        XCTAssertEqual(selection.taskID, task)
        let reloaded = await selection.closeAfterSaving(task) { selection.reloadEditor(); return true }
        XCTAssertFalse(reloaded)
        let switched = await selection.closeAfterSaving(task) { selection.open(next); return true }
        XCTAssertFalse(switched)
        XCTAssertEqual(selection.taskID, next)
        let saved = await selection.closeAfterSaving(next) { true }
        XCTAssertTrue(saved)
        XCTAssertNil(selection.taskID)
    }

    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "UTC")!
        return value
    }

    private func day(_ value: Int) -> PlanningDay {
        PlanningDay(year: 2026, month: 7, day: value, timeZoneIdentifier: "UTC")
    }

    private func fits(_ width: CGFloat, isRegular: Bool = true, isAccessibilitySize: Bool = false) -> Bool {
        PlanPaneLayout.sidePaneFits(contentWidth: width, isRegular: isRegular, isAccessibilitySize: isAccessibilitySize)
    }

    func testSidePaneNeedsRoomForBoth() {
        let least = PlanPaneLayout.minimumMainWidth + PlanPaneLayout.spacing + PlanPaneLayout.sideWidth
        XCTAssertEqual(PlanPaneLayout.minimumMainWidth, 480)
        XCTAssertTrue(fits(least))
        XCTAssertFalse(fits(least - 1), "The canvas keeps 480 points")
        XCTAssertFalse(fits(0), "Nothing is measured yet")
        XCTAssertFalse(fits(1_040, isRegular: false))
        XCTAssertFalse(fits(1_040, isAccessibilitySize: true), "Largest text needs the whole width")
    }

    func testEachLensHasItsPane() {
        let id = UUID()
        XCTAssertEqual(PlanSidePane.resolve(lens: .day, fits: true, selectedTaskID: nil), .unscheduled)
        XCTAssertEqual(PlanSidePane.resolve(lens: .day, fits: true, selectedTaskID: id), .task(id))
        XCTAssertEqual(PlanSidePane.resolve(lens: .week, fits: true, selectedTaskID: id), .backlog)
        XCTAssertNil(PlanSidePane.resolve(lens: .inbox, fits: true, selectedTaskID: id))
        XCTAssertNil(PlanSidePane.resolve(lens: .backlog, fits: true, selectedTaskID: id))
        XCTAssertNil(PlanSidePane.resolve(lens: .day, fits: false, selectedTaskID: id))
    }

    @MainActor
    func testSelectionSurvivesResize() {
        let id = UUID()
        let selection = PlanPaneSelection()
        selection.open(id)
        let shown = [1_040, 700, 1_040].map { width in
            PlanSidePane.resolve(lens: .day, fits: fits(width), selectedTaskID: selection.taskID)
        }
        XCTAssertEqual(shown, [.task(id), nil, .task(id)])
    }

    @MainActor
    func testClosingHandsFocusBackOnce() {
        let id = UUID()
        let selection = PlanPaneSelection()
        selection.open(id)
        selection.close()
        XCTAssertNil(selection.taskID)
        XCTAssertEqual(selection.takeReturnTaskID(), id)
        XCTAssertNil(selection.takeReturnTaskID())
    }

    @MainActor
    func testAPlanChangeReloadsTheEditorAndClosesItWhenTheTaskIsGone() {
        let id = UUID()
        let selection = PlanPaneSelection()
        selection.open(id)
        let before = selection.edition

        // Completed in the editor itself: the task leaves Plan's list, and the
        // editor stays so it can be reopened.
        selection.tasksDidLoad([])
        XCTAssertEqual(selection.taskID, id)

        selection.planDidChange(openTaskIDs: [id])
        XCTAssertNotEqual(selection.edition, before)
        selection.tasksDidLoad([id])
        XCTAssertEqual(selection.taskID, id)

        selection.planDidChange(openTaskIDs: [id])
        selection.tasksDidLoad([])
        XCTAssertNil(selection.taskID)
    }

    func testMoveShortcutActsOnWhatIsSelected() {
        let (shown, focused, checked) = (UUID(), UUID(), UUID())
        func targets(_ lens: PlanLens, _ pane: PlanSidePane?, focused: UUID?) -> [UUID] {
            PlanPaneLayout.moveTargets(lens: lens, sidePane: pane, focusedTaskID: focused, selectedTaskIDs: [checked])
        }
        XCTAssertEqual(targets(.day, .task(shown), focused: focused), [shown])
        XCTAssertEqual(targets(.day, .unscheduled, focused: focused), [focused])
        XCTAssertEqual(targets(.week, .backlog, focused: focused), [focused])
        XCTAssertEqual(targets(.backlog, nil, focused: nil), [checked])
        XCTAssertTrue(targets(.day, nil, focused: nil).isEmpty)
        XCTAssertTrue(targets(.inbox, nil, focused: focused).isEmpty)
    }

    func testWeekBacklogLeavesOutWhatTheBoardShowsOrADayCannotTake() {
        func task(_ title: String, on planned: PlanningDay? = nil) -> PlanningTaskSummary {
            let id = UUID()
            return PlanningTaskSummary(id: id, title: title, metadata: .init(taskID: id, planningDay: planned))
        }
        let now = calendar.date(from: DateComponents(year: 2026, month: 7, day: 14, hour: 9))!
        let sections = PlanWeekBacklog.sections(
            [
                .inbox: [task("Loose")],
                .thisWeek: [task("On the board", on: day(15)), task("From last week", on: day(8))],
                .someday: [task("One day")],
                .paused: [task("Paused")],
                .reference: [task("Let go")]
            ],
            weekDays: (12...18).map(day),
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(sections.flatMap(\.tasks).map(\.title), ["From last week", "Loose", "One day"])
    }

    func testTheBoardBesideTheBacklogShowsEveryDayInTwoRows() {
        XCTAssertEqual(PlanPaneLayout.boardRows(Array(1...7)), [[1, 2, 3, 4], [5, 6, 7]])
        XCTAssertEqual(PlanPaneLayout.boardRows([Int]()), [])
    }
}
