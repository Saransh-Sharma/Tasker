import LifeBoardContracts
import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class BriefingDayTests: XCTestCase {
    private let calendar = BriefingFixture.calendar
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 30) -> Date {
        BriefingFixture.at(hour, minute, day: day)
    }

    private func event(_ name: String, _ start: Date, _ end: Date, availability: String? = "0") -> CalendarCommitment {
        CalendarCommitment(id: name, calendarID: "work", title: name, startAt: start, endAt: end, availability: availability)
    }

    private func task(minutes: Double?, due: Date? = nil, start: Date? = nil) -> PlanningTaskSummary {
        let id = UUID()
        return PlanningTaskSummary(
            id: id, title: "Review", dueDate: due, estimatedDuration: minutes.map { $0 * 60 },
            metadata: PlanningTaskMetadata(taskID: id, planningDay: PlanningDay(date: at(0), timeZone: .gmt, calendar: calendar)),
            scheduledStartAt: start
        )
    }

    private func day(
        _ events: [CalendarCommitment], tasks: [PlanningTaskSummary] = [], blocks: [InternalTimeBlock] = [],
        coverage: BriefingCalendarStatus = .available
    ) -> BriefingDay {
        BriefingDay(
            tasks: tasks, events: events, blocks: blocks, working: [DateInterval(start: at(9), end: at(10))],
            status: coverage, now: at(9), calendar: calendar
        )
    }

    func testOverlapReplacesOnlyFirstDetailAndClearsWhenEdgesMeet() throws {
        let meeting = event("Sync", at(12, 30), at(13, 30))
        let check = event("Check", at(12, 45), at(13, 15))
        let work = task(minutes: 25, start: at(9, 30))
        let clash = day([meeting, check, check], tasks: [work])
        XCTAssertEqual(clash.busy.count, 2)
        XCTAssertFalse(clash.showsTimeline)
        XCTAssertEqual(clash.details, [.overlap([meeting, check], at(12, 45), at(13, 15)), .task(work)])
        let later = event("Check", at(13, 30), at(14))
        XCTAssertEqual(day([later, meeting], tasks: [work]).details, [.task(work), .event(meeting)])
        let ongoing = event("Brief", at(8, 30), at(9, 45))
        let early = event("Breakfast", at(8), at(9, 15))
        XCTAssertEqual(day([ongoing, early]).details.first, .overlap([early, ongoing], at(8, 30), at(9, 15)))
    }

    func testCapacityBeforeDeadlineCountsBusyTimeOnceAndKeepsOwnReservation() throws {
        let quote = task(minutes: 45, due: at(10))
        let reservation = InternalTimeBlock(title: "Work", startAt: at(9), endAt: at(9, 30), taskID: quote.id, isFixed: true)
        let noon = [event("Sync", at(12), at(13)), event("Check", at(12, 15), at(12, 45))]
        for free in [44, 45, 46] {
            let meeting = event("Morning", at(9, free), at(10))
            let result = day([meeting] + noon, tasks: [quote], blocks: [reservation])
            if free < 45 {
                XCTAssertEqual(result.details.first, .shortfall(quote, 60))
            } else {
                XCTAssertEqual(result.details.first, .overlap(noon, at(12, 15), at(12, 45)))
            }
        }
        let busy = [event("One", at(9, 35), at(10)), event("Two", at(9, 40), at(10))]
        XCTAssertEqual(day(busy, tasks: [quote]).details.first, .shortfall(quote, 600))
        XCTAssertEqual(day(busy, tasks: [quote], coverage: .denied).details, [.task(quote)])
        XCTAssertTrue(day([], tasks: [task(minutes: nil, due: at(9, 10))]).estimate == nil)
    }

    func testSomedayDeadlineNeverInflatesThePlanOrBecomesAStart() {
        var quote = task(minutes: 45, due: at(10))
        quote.metadata.planningDay = nil
        quote.metadata.unscheduledDisposition = .someday
        let block = event("Call", at(9, 35), at(10))
        let before = day([block], tasks: [quote])
        XCTAssertTrue(before.planned.isEmpty)
        XCTAssertNil(before.estimate)
        XCTAssertEqual(before.details.first, .shortfall(quote, 600))
        XCTAssertEqual(before.deadlines.map(\.id), [quote.id])
        XCTAssertEqual(before.commitments.first, .event(block))
        quote.metadata.planningDay = PlanningDay(date: at(0), timeZone: .gmt, calendar: calendar)
        quote.metadata.unscheduledDisposition = .inbox
        let after = day([block], tasks: [quote, quote])
        XCTAssertEqual(after.planned.map(\.id), [quote.id])
        XCTAssertEqual(after.estimate, 2_700)
        XCTAssertEqual(after.deadlines.map(\.dueDate), [at(10)])
        XCTAssertTrue(after.unplanned.isEmpty)
        XCTAssertTrue(day([block], tasks: []).deadlines.isEmpty)
    }

    func testRecurringExceptionsAndThreeWayOverlapKeepAllOccurrences() {
        var first = event("One", at(8), at(8, 30))
        var second = event("Two", at(10), at(10, 30))
        first.seriesID = "Repeat"
        second.seriesID = "Repeat"
        let third = event("Check-in", at(10), at(11))
        let fourth = event("Sync", at(10), at(11))
        let read = day([second, first, third, fourth, second])
        XCTAssertEqual(read.busy.count, 4)
        guard case let .overlap(events, start, end) = read.details.first else {
            return XCTFail("Expected an overlap")
        }
        XCTAssertEqual(events.count, 3)
        XCTAssertEqual(start, at(10))
        XCTAssertEqual(end, at(10, 30))
    }

    func testOverrunUsesHomeThresholdAndDoesNotGuess() {
        for excess in [29, 30, 60] {
            let work = task(minutes: Double(excess + 60))
            let result = day([], tasks: [work])
            XCTAssertEqual(result.overrun, excess >= 30 ? Double(excess * 60) : nil)
            XCTAssertNil(day([], tasks: [work], coverage: .noneSelected).overrun)
        }
    }

    func testOnlyDistinctBusyTimedOccurrencesCountForTimeline() {
        let a = event("One", at(8), at(9))
        let b = event("Two", at(9), at(10))
        let c = event("Three", at(10), at(11))
        var cancelled = event("Cancelled", at(11), at(12))
        cancelled.eventState = .cancelled
        var declined = event("Declined", at(12), at(13))
        declined.participation = .declined
        var allDay = event("Holiday", at(0), at(23))
        allDay.isAllDay = true
        let ignored = [cancelled, declined, allDay] + [nil, "1", "2", "3", "-1"].map {
            event("Other", at(10), at(11), availability: $0)
        }
        XCTAssertFalse(day([a, b, b] + ignored).showsTimeline)
        XCTAssertTrue(day([a, b, c] + ignored).showsTimeline)
        XCTAssertEqual(day([a, b, c], coverage: .failed).busy, [])
    }

    func testShortHistoryIsRightAlignedAndDeadlinesRemainReachable() throws {
        let marks = BriefingHabit.week([.openToday])
        XCTAssertEqual(marks, [.notStarted, .notStarted, .notStarted, .notStarted, .notStarted, .notStarted, .openToday])
        XCTAssertEqual(BriefingHabit.eligible(marks, goal: nil), 1)
        XCTAssertEqual(BriefingHabit.tally(done: 0, due: 1), "0 of 1 day")
        let tasks = (10...15).map { task(minutes: 10, due: at($0)) }
        let labels = BriefingLabels(calendar: calendar, reference: at(8))
        let paper = BriefingBuilder.morningPaper(day([], tasks: tasks), labels: labels)
        let deadlines = try XCTUnwrap(paper.groups.first { $0.id == .deadlines })
        XCTAssertEqual(deadlines.rows.count, 3)
        XCTAssertEqual(deadlines.all?.count, 6)
        XCTAssertEqual(labels.dueFact(at(0)), "Due today")
    }

    func testNowDoesNotRepeatCurrentTaskOrNextEvent() throws {
        let tasks = [task(minutes: 12), task(minutes: 15)]
        let labels = BriefingLabels(calendar: calendar, reference: at(8))
        var input = NowBriefingInput(now: at(8), choice: .task(.init(id: tasks[0].id, title: tasks[0].title)))
        input.ready = tasks
        input.events = [
            .init(id: "a", title: "Call", startAt: at(9), endAt: at(10)),
            .init(id: "b", title: "Check", startAt: at(11), endAt: at(12))
        ]
        input.agenda = [BriefingFixture.item(.event, "Call", at: at(9))]
        let briefing = BriefingBuilder.now(input, calendar: calendar)
        let groups = BriefingBuilder.laterToday(input, briefing: briefing, labels: labels)
        XCTAssertEqual(groups.map(\.id), [.upcoming, .work])
        XCTAssertEqual(groups.first?.rows.map(\.title), ["Check"])
        XCTAssertEqual(groups.last?.rows.map(\.route), [.taskDetail(tasks[1].id)])
    }

    func testEligibleHabitDaysExcludeDaysBeforeCreationAndDaysOff() {
        let marks: [HabitDayMarkKind] = [.notStarted, .notStarted, .dayOff, .dayOff, .done, .small, .done]
        XCTAssertEqual(BriefingHabit.eligible(marks, goal: nil), 3)
        XCTAssertEqual(BriefingHabit.eligible([.covered, .notLogged, .openToday], goal: nil), 3)
        XCTAssertNil(BriefingHabit.eligible([], goal: nil))
    }

    func testReturnIntervalRetainedOnlyOnReturnDay() throws {
        let suite = "BriefingDayTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for gap in [2, 3, 6, 7] {
            defaults.removePersistentDomain(forName: suite)
            BriefingReturn.record(daysAway: gap, now: at(8), defaults: defaults, calendar: calendar)
            BriefingReturn.record(daysAway: 0, now: at(10), defaults: defaults, calendar: calendar)
            XCTAssertEqual(BriefingReturn.days(now: at(11), defaults: defaults, calendar: calendar), gap >= 3 ? gap : nil)
            XCTAssertNil(BriefingReturn.days(now: at(0, day: 31), defaults: defaults, calendar: calendar))
        }
    }

    @MainActor
    func testNightUsesOnlySavedWorkAndPreservesDraft() async throws {
        let first = task(minutes: 20), second = task(minutes: 10)
        let reader = RecordedDayCloseReader(tasks: [first, second])
        let suite = "BriefingDayTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func store() -> DayCloseStore {
            DayCloseStore(
                reader: reader, scenarios: BriefingCloseCoordinator(reader: reader),
                day: PlanningDay(date: at(0), timeZone: .gmt, calendar: calendar), calendar: calendar,
                closureLog: DayLoopClosureLog(defaults: defaults), draftDefaults: defaults
            )
        }
        let original = store()
        await original.load()
        original.decide(.tomorrow, for: first.id)
        original.decide(.doneAnyway, for: second.id)
        let reopened = store()
        await reopened.load()
        XCTAssertEqual(reopened.decisions, original.decisions)
        let saved = BriefingSavedNight(store: reopened)
        XCTAssertEqual(saved.tasks, DayCloseTaskFacts(done: 0, left: 2, moved: 0))
        XCTAssertTrue(saved.moved.isEmpty)
        await reopened.close(now: at(21))
        XCTAssertEqual(BriefingSavedNight(store: reopened).tasks, .init(done: 1, left: 0, moved: 1))
        let afterSave = store()
        await afterSave.load()
        XCTAssertEqual(BriefingSavedNight(store: afterSave).moved, [first.id])
        XCTAssertEqual(BriefingSavedNight(store: afterSave).tasks, .init(done: 1, left: 0, moved: 1))
        await afterSave.undoClose()
        XCTAssertEqual(BriefingSavedNight(store: afterSave).tasks, saved.tasks)
        XCTAssertTrue(BriefingSavedNight(store: afterSave).moved.isEmpty)
        XCTAssertEqual(BriefingReturn.reference(.night, at: at(1, day: 31), calendar: calendar), at(0))
        XCTAssertEqual(BriefingReturn.reference(.night, at: at(3, day: 31), calendar: calendar), at(0, day: 31))
    }
}

/// The same receipt encoding the real ledger uses. A dummy success receipt
/// would not distinguish a completion from a move after relaunch.
private struct BriefingCloseCoordinator: PlanningScenarioCoordinating {
    let reader: RecordedDayCloseReader

    func apply(_ scenario: PlanningScenario) async throws -> PlanMutationReceipt {
        let payload = try JSONEncoder().encode(PlanMutation.batch(scenario.proposedMutations))
        let receipt = PlanMutationReceipt(
            id: UUID(), source: scenario.receiptSource ?? "test", summary: "test",
            forwardData: payload, undoData: Data(), createdAt: scenario.createdAt
        )
        await reader.add(PlanningReceiptRecord(receipt: receipt, state: .applied, appliedAt: scenario.createdAt))
        return receipt
    }
}
