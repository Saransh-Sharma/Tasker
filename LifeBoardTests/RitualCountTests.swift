import XCTest
@testable import LifeBoard

/// Home's row, Start the day and Close the day count the same tasks.
@MainActor
final class RitualCountTests: XCTestCase {
    private let calendar = DayCloseTestSupport.calendar

    private func makeStore(opening: Bool) throws -> DayCloseStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "RitualCountTests.\(UUID().uuidString)"))
        return DayCloseStore(
            reader: RecordedDayCloseReader(tasks: RitualTaskFixture.mixedDay),
            scenarios: KeepingScenarioCoordinator(),
            day: DayCloseTestSupport.day,
            retrospectiveDay: opening ? DayCloseTestSupport.yesterday : nil,
            calendar: calendar,
            closureLog: DayLoopClosureLog(defaults: defaults),
            proposalSignalStore: SilentProposalSignalStore(),
            automaticStarts: DayOpenAutoStartLog(defaults: defaults)
        )
    }

    func testHomeRowAndCloseTheDayAgree() async throws {
        let now = DayCloseTestSupport.time(hour: 19)
        let homeCount = HomeDayFacts.openTasks(
            in: RitualTaskFixture.mixedDay, plan: nil, now: now, calendar: calendar
        ).count
        let row = HomeDayLoopResolution.ritual(
            for: .close, marks: HomeDayMarks(), pickedCount: 0, openCount: homeCount,
            closeIsSnoozed: false, now: now, calendar: calendar
        )
        let store = try makeStore(opening: false)
        await store.load()

        XCTAssertEqual(Set(store.unfinished.map(\.title)), RitualTaskFixture.openTodayTitles)
        XCTAssertEqual(row?.fact, "\(store.remainingCount) left")
    }

    func testStartTheDaySeesEveryOpenTaskToday() async throws {
        let store = try makeStore(opening: true)
        await store.load()

        XCTAssertEqual(Set(store.openProposal.map(\.task.title)), RitualTaskFixture.openTodayTitles)
        XCTAssertEqual(store.earlier.map(\.title), ["From earlier"])
        XCTAssertEqual(store.openFromYesterday.map(\.title), ["From earlier"])
        // A waiting task is listed, but never picked for the person.
        XCTAssertEqual(store.openSelection.count, 3)
        XCTAssertFalse(store.openProposal.contains { $0.task.title == "Waiting" && store.openSelection.contains($0.id) })
    }
}
