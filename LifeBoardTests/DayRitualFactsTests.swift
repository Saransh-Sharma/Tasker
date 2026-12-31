import LifeBoardContracts
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// What the ritual screens and Home's row say after each action.
@MainActor
final class DayRitualFactsTests: XCTestCase {
    /// Both the app and the domain package declare this name; the string is the same.
    private static let taskMutation = Notification.Name("HomeTaskMutationEvent")

    private var calendar: Calendar {
        var calendar = DayCloseTestSupport.calendar
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    // MARK: Start the day

    /// Undo runs in the shell's receipt while Home is on screen, so the store
    /// has to say that tasks changed. It used to say nothing.
    func testStartingAndUndoingBothTellHome() async throws {
        let storage = try MoveTestStore()
        for _ in 0..<3 { _ = try await storage.makeTask(planned: 0, due: nil) }
        let store = try makeStore(
            reader: storage.planning,
            scenarios: DefaultPlanningScenarioCoordinator(planning: storage.planning, mutations: storage.planning),
            day: PlanningDay(date: Date()),
            retrospectiveDay: PlanningDay(date: storage.day(-1)),
            calendar: .current
        )
        await store.load()
        let source = DayOpenScenarioBuilder.receiptSource(for: store.day)

        let started = expectation(forNotification: Self.taskMutation, object: nil)
        await store.commitOpen()
        await fulfillment(of: [started], timeout: 2)
        let applied = try await storage.planning.fetchMutationReceipts(since: nil)
        XCTAssertEqual(HomeDayMarks.startedCount(source: source, in: applied), 3)

        let undone = expectation(forNotification: Self.taskMutation, object: nil)
        await store.undoOpen()
        await fulfillment(of: [undone], timeout: 2)
        let after = try await storage.planning.fetchMutationReceipts(since: nil)
        XCTAssertNil(HomeDayMarks.startedCount(source: source, in: after))
    }

    func testMustDoFollowsConfirmedPicksAndUndoWithoutReplacingTheAppointment() async throws {
        let storage = try MoveTestStore()
        var ids: [UUID] = []
        for _ in 0..<4 { ids.append(try await storage.makeTask(planned: 0, due: nil)) }
        let store = try makeStore(
            reader: storage.planning,
            scenarios: DefaultPlanningScenarioCoordinator(planning: storage.planning, mutations: storage.planning),
            day: PlanningDay(date: Date()), retrospectiveDay: PlanningDay(date: storage.day(-1)), calendar: .current
        )
        let now = storage.time(16, on: 0)
        let source = DayOpenScenarioBuilder.receiptSource(for: store.day)
        func progress() async throws -> String? {
            let records = try await storage.planning.fetchMutationReceipts(since: nil)
            return await HomeDayMarks.mustDoFact(
                source: source, in: records, on: now, reader: TaskCompletionDayReader(tasks: storage.tasks)
            )
        }
        store.startDayPicks = { 3 }
        await store.load()
        let proposed = try await progress()
        XCTAssertNil(proposed)
        for id in store.openSelection.symmetricDifference(Set(ids.prefix(3))) { store.toggleOpenSelection(id) }
        await store.commitOpen()
        var last: UUID?
        // The unchosen fourth task cannot stand in for the third one.
        for id in [ids[3], ids[0], ids[1], ids[2]] {
            let receipt = try await storage.planning.prepare(
                .setTaskCompletion(taskID: id, before: false, after: true), source: "test", summary: "test"
            )
            try await storage.planning.apply(receiptID: receipt.id)
            last = receipt.id
        }
        let fact = try await progress()
        let row = HomeDayLoopResolution.ritual(
            for: .act, marks: HomeDayMarks(isOpened: true, mustDoFact: fact),
            pickedCount: 0, openCount: 0, closeIsSnoozed: false, now: now
        )
        XCTAssertEqual(row?.mustDoFact, "Must do · 3 of 3")
        XCTAssertEqual(row?.route, .dayClose(now))
        let event = NowSelector.Event(
            id: "later", title: "Dentist", startAt: now.addingTimeInterval(900), endAt: now.addingTimeInterval(2_700)
        )
        XCTAssertEqual(NowSelector.select(.init(events: [event], finishedCount: 4), now: now), .event(event))
        try await storage.planning.undo(receiptID: XCTUnwrap(last))
        let reopened = try await progress()
        XCTAssertEqual(reopened, "Must do · 2 of 3")
        await store.undoOpen()
        let removed = try await progress()
        XCTAssertNil(removed)
    }

    /// The row counts what was committed, not every must-do task there is.
    func testTheRowCountsWhatWasCommitted() {
        let marks = HomeDayMarks(isOpened: true, startedCount: 2)
        let row = HomeDayLoopResolution.ritual(
            for: .commit, marks: marks, pickedCount: 5, openCount: 7, closeIsSnoozed: false,
            now: DayCloseTestSupport.time(hour: 8), calendar: calendar
        )
        XCTAssertEqual(row?.fact, "2 picked")
    }

    /// At 12:11 AM the row said "1 picked" for three: it counted yesterday.
    func testAfterMidnightStartingCountsTodayAndClosingCountsYesterday() {
        let now = DayCloseTestSupport.time(hour: 0, minute: 11)
        let tasks = (0..<3).map { RitualTaskFixture.task("New \($0)", planned: DayCloseTestSupport.day, mustDo: true) }
            + [RitualTaskFixture.task("Old", planned: DayCloseTestSupport.yesterday, mustDo: true)]
        let counts = HomeRitualCounts(
            today: TodaysOpenTasks.all(in: tasks, on: now, calendar: calendar),
            closing: TodaysOpenTasks.all(in: tasks, on: RitualWindow.day(for: now, calendar: calendar), calendar: calendar)
        )
        XCTAssertEqual(counts.picked, 3)
        XCTAssertEqual(counts.open, 3)
        XCTAssertEqual(counts.left, 1)

        let row = HomeDayLoopResolution.ritual(
            for: .close, marks: HomeDayMarks(), pickedCount: counts.picked, openCount: counts.open,
            leftCount: counts.left, closeIsSnoozed: false, now: now, calendar: calendar
        )
        XCTAssertEqual(row?.title, "Close Thursday")
        XCTAssertEqual(row?.fact, "1 left")
    }

    // MARK: Close the day

    func testTheFactsFollowEveryAction() async throws {
        let tasks = (0..<9).map { RitualTaskFixture.task("Task \($0)", planned: DayCloseTestSupport.day) }
        let store = try makeStore(reader: RecordedDayCloseReader(tasks: tasks))
        await store.load()
        XCTAssertEqual(store.taskFacts, DayCloseTaskFacts(done: 0, left: 9, moved: 0))

        let first = try XCTUnwrap(store.currentCard?.id)
        store.decide(.doneAnyway, for: first)
        XCTAssertEqual(store.taskFacts, DayCloseTaskFacts(done: 1, left: 8, moved: 0))

        store.moveAllToTomorrow()
        let decided = store.taskFacts
        XCTAssertEqual(decided, DayCloseTaskFacts(done: 1, left: 0, moved: 8))
        XCTAssertEqual(text(decided), "1 done · 8 moved")

        await store.close()
        XCTAssertTrue(store.alreadyClosed)
        XCTAssertEqual(store.taskFacts, decided, "Closing changes nothing about the day")
    }

    func testBringingACardBackTakesItOffTheCount() async throws {
        let tasks = (0..<2).map { RitualTaskFixture.task("Task \($0)", planned: DayCloseTestSupport.day) }
        let store = try makeStore(reader: RecordedDayCloseReader(tasks: tasks))
        await store.load()
        store.moveAllToTomorrow()
        store.bringBackLastCard()
        XCTAssertEqual(store.taskFacts, DayCloseTaskFacts(done: 0, left: 2, moved: 0))
    }

    /// A closed day opened again reads its facts from what was saved, and a
    /// task moved earlier in the day counts too.
    func testTheFactsAreTheSameAfterARelaunch() async throws {
        let storage = try MoveTestStore()
        let earlier = try await storage.makeTask(planned: 0, due: nil)
        let done = try await storage.makeTask(planned: 0, due: nil)
        let carried = try await storage.makeTask(planned: 0, due: storage.day(0))
        _ = try await storage.makeTask(planned: 0, due: nil)
        _ = try await storage.moves.move(taskIDs: [earlier], to: .tomorrow)

        func open() async throws -> DayCloseStore {
            let store = try makeStore(
                reader: storage.planning,
                scenarios: DefaultPlanningScenarioCoordinator(planning: storage.planning, mutations: storage.planning),
                day: PlanningDay(date: Date()), calendar: .current
            )
            store.moveTasks = storage.moves
            await store.load()
            return store
        }
        let store = try await open()
        XCTAssertEqual(store.taskFacts, DayCloseTaskFacts(done: 0, left: 3, moved: 1))
        store.record(.doneAnyway, for: done)
        store.record(.tomorrow, for: carried)
        await store.close()
        let expected = DayCloseTaskFacts(done: 1, left: 1, moved: 2)
        XCTAssertEqual(store.taskFacts, expected)

        let relaunched = try await open()
        XCTAssertTrue(relaunched.alreadyClosed)
        XCTAssertEqual(relaunched.taskFacts, expected)
    }

    // MARK: After midnight

    func testClosingAfterMidnightLoadsWhatHomeCounted() async throws {
        let oneAM = DayCloseTestSupport.time(hour: 1).addingTimeInterval(24 * 3_600)
        let closing = RitualWindow.day(for: oneAM, calendar: calendar)
        let store = try makeStore(
            reader: RecordedDayCloseReader(tasks: RitualTaskFixture.mixedDay),
            day: PlanningDay(date: closing, timeZone: calendar.timeZone, calendar: calendar)
        )
        await store.load()
        XCTAssertEqual(Set(store.unfinished.map(\.title)), RitualTaskFixture.openTodayTitles)
        XCTAssertEqual(
            store.taskFacts.left, TodaysOpenTasks.all(in: RitualTaskFixture.mixedDay, on: closing, calendar: calendar).count
        )
    }

    func testTheTitleNamesADayThatIsOver() {
        func title(_ daysAgo: Double) -> String {
            let now = DayCloseTestSupport.time(hour: 1)
            return RitualWindow.closeTitle(for: now.addingTimeInterval(-daysAgo * 24 * 3_600), now: now, calendar: calendar)
        }
        XCTAssertEqual(title(0), "Close the day")
        XCTAssertEqual(title(1), "Close Thursday")
        XCTAssertEqual(title(6), "Close Saturday")
        XCTAssertEqual(title(7), "Close Jul 24", "The same weekday would name two days")
    }

    // MARK: Helpers

    private func text(_ facts: DayCloseTaskFacts) -> String? {
        DayCloseHeader.text(done: facts.done, left: facts.left, moved: facts.moved, focusMinutes: nil, habits: nil)
    }

    private func makeStore(
        reader: any DayCloseReading,
        scenarios: any PlanningScenarioCoordinating = KeepingScenarioCoordinator(),
        day: PlanningDay = DayCloseTestSupport.day,
        retrospectiveDay: PlanningDay? = nil,
        calendar: Calendar = DayCloseTestSupport.calendar
    ) throws -> DayCloseStore {
        let suite = "DayRitualFactsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return DayCloseStore(
            reader: reader,
            completions: StubCompletions(),
            scenarios: scenarios,
            day: day,
            retrospectiveDay: retrospectiveDay,
            calendar: calendar,
            closureLog: DayLoopClosureLog(defaults: defaults),
            proposalSignalStore: SilentProposalSignalStore(),
            automaticStarts: DayOpenAutoStartLog(defaults: defaults)
        )
    }
}
