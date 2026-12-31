import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// A pause with an end is a vacation; one without is the paused flag. Neither
/// sends a reminder.
final class HabitPauseTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    func testPauseUndoPreservesLaterBreakAndRestoresOneReminder() async throws {
        let fixture = try await HabitTimeOffFixture(titles: ["Water"])
        let id = fixture.ids[0]
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 8)))
        let pause = try await fixture.store.pause(.habit(id), for: .week, now: date, calendar: calendar)
        let days = Set([20, 21].map { PlanningDay(year: 2027, month: 1, day: $0, timeZoneIdentifier: calendar.timeZone.identifier) })
        try await fixture.store.changeDaysOff(adding: days, removing: [], for: .habit(id))
        try await fixture.store.undo(XCTUnwrap(pause))
        let restored = try await fixture.store.status(of: .habit(id), now: date, calendar: calendar)
        XCTAssertEqual(restored.pause, .active)
        XCTAssertEqual(restored.policy?.offDays, days)
        XCTAssertEqual(requests(row(), policy: restored.policy, now: date).count, 1)
    }

    func testUndoFromAnEarlierPausePreservesTheNewVacation() async throws {
        let fixture = try await HabitTimeOffFixture(titles: ["Read"])
        let id = fixture.ids[0]
        let first = try await fixture.store.pause(.habit(id), for: .week, now: day(4), calendar: calendar)
        _ = try await fixture.store.resume(.habit(id), now: day(5), calendar: calendar)
        _ = try await fixture.store.pause(.habit(id), for: .week, now: day(6), calendar: calendar)
        let before = try await fixture.policy(of: id)
        try await fixture.store.undo(XCTUnwrap(first))
        let after = try await fixture.policy(of: id)
        XCTAssertEqual(after?.vacationRanges, before?.vacationRanges)
        XCTAssertEqual(after?.resumeDate(after: day(7), calendar: calendar), day(13))
    }

    func testPauseForAWeekIsAVacationWithAResumeDate() async throws {
        let fixture = try await HabitTimeOffFixture(titles: ["Read"])
        let id = fixture.ids[0]

        let saved = try await fixture.store.pause(.habit(id), for: .week, now: day(4, hour: 15), calendar: calendar)
        let receipt = try XCTUnwrap(saved)

        XCTAssertEqual(receipt.message, "Read paused until Aug 11")
        XCTAssertEqual(fixture.isPaused(id), false, "It comes back by itself")
        let stored = try await fixture.policy(of: id)
        let range = try XCTUnwrap(stored?.vacationRanges.first)
        XCTAssertEqual([range.startDay.day, range.endDay.day], [4, 10])
        XCTAssertEqual(stored?.resumeDate(after: day(8), calendar: calendar), day(11))
        XCTAssertNil(stored?.resumeDate(after: day(11), calendar: calendar))

        try await fixture.store.undo(receipt)
        let undone = try await fixture.policy(of: id)
        XCTAssertEqual(undone?.vacationRanges, [])
    }

    func testAPauseUntilADateEndsTheDayBefore() {
        let range = HabitPauseLength.until(day(6, hour: 20)).vacation(from: day(4, hour: 15), calendar: calendar)
        XCTAssertEqual(range?.endDay.day, 5)
        XCTAssertNil(HabitPauseLength.until(day(4)).vacation(from: day(4), calendar: calendar), "No day left to pause")
    }

    func testResumingEarlyKeepsTheDaysAlreadyTaken() async throws {
        let fixture = try await HabitTimeOffFixture(titles: ["Read"])
        let id = fixture.ids[0]
        _ = try await fixture.store.pause(.habit(id), for: .week, now: day(4), calendar: calendar)

        let resumed = try await fixture.store.resume(.habit(id), now: day(6), calendar: calendar)

        XCTAssertEqual(resumed?.message, "Read resumed")
        let stored = try await fixture.policy(of: id)
        XCTAssertEqual(stored?.vacationRanges.map(\.endDay.day), [5])
    }

    func testPausingEveryHabitLeavesAPausedOneAloneOnUndo() async throws {
        let fixture = try await HabitTimeOffFixture(titles: ["Read", "Run", "Swim"])
        let already = fixture.ids[2]
        _ = try await fixture.store.pause(.habit(already), for: .untilResumed, now: day(4), calendar: calendar)
        XCTAssertEqual(fixture.isPaused(already), true)

        let saved = try await fixture.store.pause(.all, for: .week, now: day(4), calendar: calendar)
        let receipt = try XCTUnwrap(saved)
        XCTAssertEqual(receipt.message, "2 habits paused until Aug 11")
        let status = try await fixture.store.status(of: .all, now: day(4), calendar: calendar)
        XCTAssertNotEqual(status.pause, .active)

        try await fixture.store.undo(receipt)
        XCTAssertEqual(fixture.isPaused(already), true)
        let read = try await fixture.store.status(of: .habit(fixture.ids[0]), now: day(4), calendar: calendar)
        XCTAssertEqual(read.pause, .active)
    }

    func testAQuitHabitFollowsTheSamePause() async throws {
        let fixture = try await HabitTimeOffFixture(titles: ["No sugar"], kind: .negative)
        let receipt = try await fixture.store.pause(.habit(fixture.ids[0]), for: .week, now: day(4), calendar: calendar)
        XCTAssertEqual(receipt?.message, "No sugar paused until Aug 11")
        XCTAssertEqual(firingDays(row(kind: .negative), policy: week(), now: day(4, hour: 8)), [11, 12, 13, 14])
    }

    // MARK: Reminders

    func testNoReminderIsScheduledInsideAPause() {
        for cadence in [HabitCadenceDraft.daily(), .weekly(daysOfWeek: [1, 3, 5]), .interval(days: 2)] {
            let requests = requests(row(cadence), policy: week(), now: day(4, hour: 8))
            XCTAssertFalse(requests.isEmpty)
            for request in requests {
                XCTAssertFalse(request.trigger(calendar: calendar).repeats, "A repeating one fires through the pause")
                XCTAssertGreaterThanOrEqual(request.date ?? .distantPast, day(11))
            }
        }
        XCTAssertTrue(requests(row(isPaused: true), policy: nil, now: day(4)).isEmpty)
    }

    func testRemindersResumeOnTheResumeDate() {
        XCTAssertEqual(firingDays(row(), policy: week(), now: day(4, hour: 8)), [11, 12, 13, 14])
        // Once it is over they repeat again.
        XCTAssertEqual(requests(row(), policy: week(), now: day(11, hour: 8)).map(\.date), [nil])
    }

    func testALongPauseStillHasItsFirstReminder() {
        var policy = HabitResiliencePolicy(habitID: UUID())
        let resume = calendar.date(byAdding: .day, value: 120, to: day(4))!
        policy.vacationRanges = [HabitPauseLength.until(resume).vacation(from: day(4), calendar: calendar)!]
        let first = requests(row(), policy: policy, now: day(4, hour: 8)).first?.date
        XCTAssertEqual(first.map { calendar.startOfDay(for: $0) }, resume)
    }

    func testADayOffIsSkippedAndAFarOneChangesNothing() {
        func off(_ number: Int) -> HabitResiliencePolicy {
            HabitResiliencePolicy(habitID: UUID(), offDays: [
                PlanningDay(year: 2026, month: 8, day: number, timeZoneIdentifier: "America/New_York")
            ])
        }
        XCTAssertEqual(firingDays(row(), policy: off(5), now: day(4, hour: 8)), [4, 6, 7, 8])
        XCTAssertEqual(requests(row(), policy: off(30), now: day(4, hour: 8)).map(\.date), [nil])
    }

    /// Home, Track and the board ask nothing of a habit away for a week.
    func testAHabitInsideAPauseIsNotActive() async throws {
        let paused = row(), active = row()
        var policy = week()
        policy.habitID = paused.habitID
        let stored = policy
        let library = GetHabitLibraryUseCase(
            readRepository: HabitBoardHistoryStub(rows: [paused, active]), policies: { return [stored] }
        )
        func rows(on date: Date) async throws -> [UUID] {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HabitLibraryRow], Error>) in
                library.executeActive(now: date) { continuation.resume(with: $0) }
            }.map(\.habitID)
        }
        // Noon, so the day is the same in the device's own time zone.
        let during = try await rows(on: day(6, hour: 12)), after = try await rows(on: day(20, hour: 12))
        XCTAssertEqual(during, [active.habitID])
        XCTAssertEqual(after, [paused.habitID, active.habitID])
    }

    // MARK: Helpers

    /// Tuesday 4 to Monday 10 August 2026.
    private func week() -> HabitResiliencePolicy {
        HabitResiliencePolicy(
            habitID: UUID(), vacationRanges: [HabitPauseLength.week.vacation(from: day(4), calendar: calendar)!]
        )
    }

    private func requests(_ row: HabitLibraryRow, policy: HabitResiliencePolicy?, now: Date) -> [HabitReminderRequest] {
        HabitReminderPolicy.requests(for: row, policy: policy, now: now, calendar: calendar)
    }

    private func firingDays(_ row: HabitLibraryRow, policy: HabitResiliencePolicy, now: Date) -> [Int] {
        requests(row, policy: policy, now: now).compactMap(\.date).map { calendar.component(.day, from: $0) }
    }

    private func row(
        _ cadence: HabitCadenceDraft = .daily(), kind: HabitKind = .positive, isPaused: Bool = false
    ) -> HabitLibraryRow {
        HabitLibraryRow(
            habitID: UUID(), title: "Read", kind: kind, trackingMode: .dailyCheckIn, cadence: cadence,
            lifeAreaID: nil, lifeAreaName: "Mind", isPaused: isPaused, isArchived: false,
            currentStreak: 0, bestStreak: 0, reminderWindowStart: "09:30", scheduleAnchor: day(1)
        )
    }

    private func day(_ number: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 8, day: number, hour: hour))!
    }
}
