import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// A paused habit is found where habits are listed, and every list says when it
/// is back. A pause with an end is not on the habit's own row.
final class HabitPausedListTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    func testTheLibraryPutsBothKindsOfPauseTogether() {
        let active = row("Read"), away = row("Run"), stopped = row("Swim", isPaused: true), archived = row("Old", isArchived: true)
        let split = HabitLibrarySplit(
            rows: [active, away, stopped, archived], policies: [week(for: away.habitID)], now: day(29), calendar: calendar
        )
        XCTAssertEqual(split.active, [active])
        XCTAssertEqual(split.archived, [archived])
        XCTAssertEqual(split.paused.map(\.row), [away, stopped])
        XCTAssertEqual(split.paused.map { $0.state.title(calendar: calendar) }, ["Paused until Jan 5", "Paused"])
    }

    @MainActor
    func testTheBoardKeepsPausedHabitsOneFoldAway() {
        let active = row("Read"), stopped = row("Swim", isPaused: true)
        let viewModel = HabitBoardHistoryStub(rows: [active, stopped]).makeViewModel()
        viewModel.refresh()
        waitForHabitBoard { viewModel.boardRows.isEmpty == false }
        XCTAssertEqual(viewModel.boardRows.map(\.habitID), [active.habitID])
        XCTAssertEqual(viewModel.pausedHabits, [PausedHabit(row: stopped, state: .untilResumed)])
    }

    func testHabitSettingsNamesTheDayAPauseEnds() {
        let policy = week(for: UUID())
        XCTAssertEqual(
            HabitPolicyLine.text(policy, now: day(29), calendar: calendar),
            "Paused until Jan 5 · Recovery on · Grade and streak"
        )
        XCTAssertEqual(
            HabitPolicyLine.text(policy, now: day(20), calendar: calendar),
            "Pause starts Dec 29 · Recovery on · Grade and streak"
        )
        // 8 January: it is over.
        XCTAssertEqual(HabitPolicyLine.text(policy, now: day(39), calendar: calendar), "Recovery on · Grade and streak")
        XCTAssertEqual(
            HabitPolicyLine.text(HabitResiliencePolicy(habitID: UUID()), isPaused: true, now: day(29), calendar: calendar),
            "Paused · Recovery on · Grade and streak"
        )
    }

    @MainActor
    func testLifeManagementKnowsAPauseThatEnds() {
        let habit = row("Run")
        XCTAssertEqual(LifeManagementView.pause(of: habit, stored: [:]), .active)
        XCTAssertEqual(LifeManagementView.pause(of: habit, stored: [habit.habitID: .until(day(36))]), .until(day(36)))
        XCTAssertEqual(LifeManagementView.pause(of: row("Swim", isPaused: true), stored: [:]), .untilResumed)
    }

    func testTheSummaryCountsPausedHabitsAndDaysAhead() async throws {
        let fixture = try await HabitTimeOffFixture(titles: ["Read", "Run"])
        let off = [day(28), day(30), day(31)].map { PlanningDay(date: $0, timeZone: calendar.timeZone, calendar: calendar) }
        try await fixture.store.changeDaysOff(adding: Set(off), removing: [], for: .all)

        let before = try await fixture.store.summary(now: day(29), calendar: calendar)
        XCTAssertEqual(before, HabitTimeOffSummary(habits: 2, paused: 0, daysOff: 2), "Each date once, and only from today on")

        _ = try await fixture.store.pause(.all, for: .week, now: day(29), calendar: calendar)
        let after = try await fixture.store.summary(now: day(29), calendar: calendar)
        XCTAssertEqual(after.paused, 2)
        let pauses = try await fixture.store.pauses(now: day(29), calendar: calendar)
        XCTAssertEqual(Set(pauses.values.map { $0.title(calendar: calendar) }), ["Paused until Jan 5"])
    }

    // MARK: Helpers

    /// Tuesday 29 December 2026 to Monday 4 January 2027.
    private func week(for habitID: UUID) -> HabitResiliencePolicy {
        HabitResiliencePolicy(
            habitID: habitID, vacationRanges: [HabitPauseLength.week.vacation(from: day(29), calendar: calendar)!]
        )
    }

    private func row(_ title: String, isPaused: Bool = false, isArchived: Bool = false) -> HabitLibraryRow {
        HabitLibraryRow(
            habitID: UUID(), title: title, kind: .positive, trackingMode: .dailyCheckIn, lifeAreaID: nil,
            lifeAreaName: "Mind", isPaused: isPaused, isArchived: isArchived, currentStreak: 0, bestStreak: 0
        )
    }

    /// December 2026; 36 is 5 January 2027.
    private func day(_ number: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: number))!
    }
}
