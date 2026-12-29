import XCTest
@testable import LifeBoard

/// A task that changes day takes its time blocks with it, in the same change.
final class PlanBlocksFollowTasksTests: XCTestCase {
    private let taskID = UUID()

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    private func at(_ hour: Int, day: Int = 0) -> Date {
        // 2026-07-14 00:00 UTC.
        Date(timeIntervalSince1970: 1_783_987_200 + TimeInterval(day * 86_400 + hour * 3_600))
    }

    private func planningDay(_ day: Int) -> PlanningDay {
        PlanningDay(date: at(0, day: day), timeZone: calendar.timeZone, calendar: calendar)
    }

    private func change(from: PlanningDay?, to: PlanningDay?) -> PlanMutation {
        var before = PlanningTaskMetadata(taskID: taskID)
        before.planningDay = from
        var after = before
        after.planningDay = to
        return .saveTaskMetadata(before: before, after: after)
    }

    private func block(day: Int = 0, taskID: UUID?) -> InternalTimeBlock {
        InternalTimeBlock(title: "Write spec", startAt: at(15, day: day), endAt: at(16, day: day), taskID: taskID)
    }

    private func following(_ mutations: [PlanMutation], _ blocks: [InternalTimeBlock], now: Date) -> [PlanMutation] {
        PlanBlocksFollowTasks.mutations(following: mutations, blocks: blocks, now: now, calendar: calendar)
    }

    func testBlockMovesToTomorrowAtItsClockTime() throws {
        let mine = block(taskID: taskID)
        let result = following(
            [change(from: planningDay(0), to: planningDay(1))],
            [mine, block(taskID: UUID()), block(taskID: nil)],
            now: at(12)
        )
        XCTAssertEqual(result.count, 1, "Only this task\u{2019}s block")
        guard case let .saveTimeBlock(before, after)? = result.first else { return XCTFail("Expected a move") }
        XCTAssertEqual(before, mine)
        XCTAssertEqual(after.startAt, at(15, day: 1))
        XCTAssertEqual(after.endAt, at(16, day: 1))
    }

    func testBlockIsRemovedWhenTheTaskLeavesTheDay() {
        let mine = block(taskID: taskID)
        XCTAssertEqual(
            following([change(from: planningDay(0), to: nil)], [mine], now: at(12)),
            [.deleteTimeBlock(mine)]
        )
    }

    func testBlockIsRemovedWhenItsTimeHasGoneByOnTheNewDay() {
        let tomorrow = block(day: 1, taskID: taskID)
        XCTAssertEqual(
            following([change(from: planningDay(1), to: planningDay(0))], [tomorrow], now: at(18)),
            [.deleteTimeBlock(tomorrow)]
        )
    }

    func testBlockTheChangeAlreadyMovesIsLeftAlone() {
        let mine = block(taskID: taskID)
        var moved = mine
        moved.startAt = at(9, day: 1)
        moved.endAt = at(10, day: 1)
        let batch = PlanMutation.batch([
            change(from: planningDay(0), to: planningDay(1)),
            .saveTimeBlock(before: mine, after: moved)
        ])
        XCTAssertTrue(following([batch], [mine], now: at(12)).isEmpty)
    }

    func testNothingIsReadWhenNoTaskChangesDay() {
        let same = change(from: planningDay(0), to: planningDay(0))
        XCTAssertNil(PlanBlocksFollowTasks.searchRange(for: [same], now: at(12), calendar: calendar))
    }

    func testPlacedButUnplannedTaskKeepsABlockAlreadyOnItsNewDay() {
        let tomorrow = block(day: 1, taskID: taskID)
        XCTAssertTrue(following([change(from: nil, to: planningDay(1))], [tomorrow], now: at(12)).isEmpty)
    }
}
