import XCTest
@testable import LifeBoard

/// A full day is not a task that slipped: the two get different lines.
final class PlanDecisionPriorityTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_783_987_200)

    private func snapshot(
        planned: TimeInterval,
        blocks: [InternalTimeBlock] = [],
        tasks: [PlanningTaskSummary] = []
    ) -> PlanDaySnapshot {
        PlanDaySnapshot(
            day: PlanningDay(year: 2026, month: 7, day: 14, timeZoneIdentifier: "UTC"),
            capacity: CapacityBudget(
                workingDuration: 2 * 3_600,
                fixedCalendarDuration: 0,
                internalFixedDuration: 0,
                bufferDuration: 0,
                plannedEstimatedDuration: planned,
                missingEstimateCount: 0
            ),
            commitments: [],
            blocks: blocks,
            plannedTasks: tasks,
            unscheduledTasks: [],
            generatedAt: start
        )
    }

    private func passed(_ title: String) -> (InternalTimeBlock, PlanningTaskSummary) {
        let id = UUID()
        return (
            InternalTimeBlock(title: title, startAt: start, endAt: start.addingTimeInterval(1_800), taskID: id),
            PlanningTaskSummary(id: id, title: title, metadata: .init(taskID: id))
        )
    }

    private func proposals(_ snapshot: PlanDaySnapshot) -> [PlanRepairProposal] {
        DeterministicPlanRepairService().proposals(for: snapshot, now: start.addingTimeInterval(7_200))
    }

    func testOverloadOnlyDayReadsAsOverCapacity() {
        let day = snapshot(planned: 3 * 3_600)
        XCTAssertEqual(proposals(day).map(\.trigger), [.overloadedWindow], "The service still reports the overload")
        let repairs = PlanDecisionLineKind.needsNewTime(proposals(day))
        XCTAssertTrue(repairs.isEmpty)
        XCTAssertEqual(
            PlanDecisionLineKind.resolve(
                hasActiveFocus: false, hasPendingReflection: false, hasStagedScenario: false,
                repairCount: repairs.count, isOverCapacityToday: true, calendarNotRequested: true
            ),
            .overCapacity
        )
    }

    func testRepairLineNamesTheWork() {
        let (block, task) = passed("Write spec")
        let one = snapshot(planned: 3 * 3_600, blocks: [block], tasks: [task])
        let repairs = PlanDecisionLineKind.needsNewTime(proposals(one))
        XCTAssertEqual(repairs.count, 1, "The overload is not counted as a task")
        XCTAssertEqual(PlanDecisionLineKind.repairTitle(repairs, in: one), "Write spec needs a new time")

        let (otherBlock, otherTask) = passed("Call mom")
        let two = snapshot(planned: 0, blocks: [block, otherBlock], tasks: [task, otherTask])
        let title = PlanDecisionLineKind.repairTitle(PlanDecisionLineKind.needsNewTime(proposals(two)), in: two)
        XCTAssertTrue(title.hasSuffix(", 1 more to move"), title)
    }

    func testShortTitleKeepsTheDate() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12))!
        let short = PlanCapacityCopy.shortDayTitle(PlanningDay(date: now), now: now)
        XCTAssertTrue(short.hasPrefix("Today · "), short)
        XCTAssertLessThan(short.count, PlanCapacityCopy.dayTitle(PlanningDay(date: now), now: now).count)
    }

    func testHeaderIsOnlyWhereItSaysSomethingNew() {
        XCTAssertEqual(PlanLens.allCases.filter(PlanOrientationBar.isShown(on:)), [.day, .week])
    }

    func testFocusRunsForTheEstimateOrTwentyFiveMinutes() {
        let id = UUID()
        var task = PlanningTaskSummary(id: id, title: "Write spec", metadata: .init(taskID: id))
        XCTAssertEqual(PlanQuickFocus.hint(for: task).duration, 25 * 60)
        task.estimatedDuration = 45 * 60
        XCTAssertEqual(PlanQuickFocus.hint(for: task).duration, 45 * 60)
    }
}
