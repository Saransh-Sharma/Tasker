import XCTest
@testable import LifeBoard

@MainActor
final class DayCloseHeaderTests: XCTestCase {
    private let day = DayCloseTestSupport.day

    private func makeStore(
        _ tasks: [PlanningTaskSummary],
        done: Int = 0,
        coordinator: KeepingScenarioCoordinator = KeepingScenarioCoordinator()
    ) throws -> DayCloseStore {
        let marks = (0..<done).map {
            DayCloseCompletionMark(id: UUID(), title: "Done \($0)", completedAt: DayCloseTestSupport.time(hour: 9 + $0))
        }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "DayCloseHeaderTests.\(UUID().uuidString)"))
        return DayCloseStore(
            reader: RecordedDayCloseReader(tasks: tasks),
            completions: StubCompletions(marks: marks),
            scenarios: coordinator,
            day: day,
            calendar: DayCloseTestSupport.calendar,
            closureLog: DayLoopClosureLog(defaults: defaults)
        )
    }

    private var three: [PlanningTaskSummary] {
        ["A", "B", "C"].map { RitualTaskFixture.task($0, planned: day) }
    }

    func testDoneCountUsesCompletions() async throws {
        let store = try makeStore(three, done: 2)
        await store.load()

        let text = DayCloseHeader.text(
            done: store.ribbon?.summary.completedCount, left: store.remainingCount,
            focusMinutes: 100, habits: DayHabitTally(kept: 2, due: 3)
        )
        XCTAssertEqual(text, "2 done · 3 left · 1h 40m focus · 2 of 3 habits")
    }

    func testUnknownAndZeroFactsAreLeftOut() {
        XCTAssertNil(DayCloseHeader.text(done: nil, left: 0, focusMinutes: nil, habits: nil))
        XCTAssertNil(DayCloseHeader.text(done: 0, left: 0, focusMinutes: 0, habits: DayHabitTally(kept: 0, due: 0)))
        XCTAssertEqual(DayCloseHeader.text(done: nil, left: 1, focusMinutes: 60, habits: nil), "1 left · 1h focus")
    }

    func testAllToTomorrowIsOneUndo() async throws {
        let tasks = three
        let coordinator = KeepingScenarioCoordinator()
        let store = try makeStore(tasks, coordinator: coordinator)
        await store.load()
        let first = try XCTUnwrap(store.currentCard?.id)
        store.record(.someday, for: first)

        store.moveAllToTomorrow()
        XCTAssertEqual(store.remainingCount, 0)

        // One Undo brings back the two moved together, and only those.
        store.bringBackLastCard()
        XCTAssertEqual(store.remainingCount, 2)
        XCTAssertEqual(store.decisions, [first: .someday])

        store.moveAllToTomorrow()
        await store.close()
        let applied = await coordinator.scenarios
        XCTAssertEqual(applied.count, 1)
        XCTAssertEqual(applied.first?.proposedMutations.count, 3)
        XCTAssertEqual(store.closeReceiptText, "Day closed · 3 moved")
    }

    func testAPickedTimeWritesOneBlockTomorrowAndNoneOtherwise() async throws {
        let tasks = three
        for picksTime in [false, true] {
            let coordinator = KeepingScenarioCoordinator()
            let store = try makeStore(tasks, coordinator: coordinator)
            await store.load()
            store.setAnchor(tasks[0].id)
            let start = try XCTUnwrap(store.anchorStartTimes.first)
            if picksTime { store.setAnchorStart(start) }
            await store.close()

            let applied = await coordinator.scenarios
            let blocks = (applied.first?.proposedMutations ?? []).compactMap { mutation -> InternalTimeBlock? in
                guard case .saveTimeBlock(nil, let block) = mutation else { return nil }
                return block
            }
            XCTAssertEqual(blocks.map(\.startAt), picksTime ? [start] : [])
            XCTAssertEqual(blocks.map(\.taskID), picksTime ? [tasks[0].id] : [])
        }
    }

    func testABusyHourIsNotOffered() {
        let calendar = DayCloseTestSupport.calendar
        let busy = [DateInterval(start: DayCloseTestSupport.time(hour: 8), end: DayCloseTestSupport.time(hour: 9, minute: 30))]
        let starts = DayCloseFirstTomorrow.startTimes(
            on: DayCloseTestSupport.time(hour: 0), duration: 30 * 60, busy: busy, limit: 2, calendar: calendar
        )
        XCTAssertEqual(starts, [DayCloseTestSupport.time(hour: 7), DayCloseTestSupport.time(hour: 10)])
    }

    func testABlockAlreadyFollowingTheTaskIsMovedNotDoubled() {
        let task = three[0]
        let block = InternalTimeBlock(
            title: "A", startAt: DayCloseTestSupport.time(hour: 15), endAt: DayCloseTestSupport.time(hour: 16), taskID: task.id
        )
        let start = DayCloseTestSupport.time(hour: 9)
        let placed = DayCloseFirstTomorrow.placing(
            task, at: start, in: [.saveTimeBlock(before: block, after: block)], now: start
        )
        guard placed.count == 1, case .saveTimeBlock(_, let moved) = placed[0] else {
            return XCTFail("Expected one block")
        }
        XCTAssertEqual(moved.startAt, start)
        XCTAssertEqual(moved.duration, 3_600)
    }
}
