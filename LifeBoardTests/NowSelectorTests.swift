import LifeBoardContracts
import LifeBoardDomain
import XCTest
@testable import LifeBoard

@MainActor
final class NowSelectorTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()
    /// Tuesday, 10:18 AM.
    private var now: Date { at(10, 18) }

    func testFirstCaptureCanStartEarlyWithoutReschedulingOrOverridingAvailability() throws {
        let friday = try XCTUnwrap(calendar.date(byAdding: .day, value: 3, to: at(15)))
        var saved = task("Send the handoff", due: friday)
        let first = OnboardingFirstAction(taskID: saved.id, title: "Old title", dueDate: friday, firstDay: now)
        func candidate(at date: Date) -> NowSelector.TaskItem? {
            first.startableTask(in: [saved], now: date, calendar: calendar)
        }
        XCTAssertEqual(candidate(at: now)?.title, saved.title)
        XCTAssertEqual(candidate(at: now)?.dueAt, friday)
        XCTAssertTrue(NowTaskPool.today(in: [saved], now: now, calendar: calendar).ready.isEmpty)
        XCTAssertNil(first.startableTask(in: [], now: now, calendar: calendar))
        XCTAssertNil(candidate(at: now.addingTimeInterval(86_400)))
        saved.dependenciesReady = false
        XCTAssertNil(candidate(at: now))
        saved.dependenciesReady = true
        saved.metadata.unscheduledDisposition = .someday
        XCTAssertNil(candidate(at: now))
    }

    func testPriorityOrder() {
        let focus = NowSelector.Focus(sessionID: UUID(), taskID: nil, hasEnded: false)
        let ended = NowSelector.Focus(sessionID: UUID(), taskID: nil, hasEnded: true)
        let event = NowSelector.Event(id: "review", title: "Design review", startAt: at(10, 30), endAt: at(11))
        let dose = NowSelector.Dose(id: UUID(), scheduledAt: at(8))
        let task = NowSelector.TaskItem(id: UUID(), title: "Draft update")
        let routine = NowSelector.Routine(id: UUID(), title: "Stretch")
        var day = NowSelector.Input(
            focus: focus, events: [event], doses: [dose], permitsSensitiveContent: true,
            tasks: [task], routines: [routine], finishedCount: 6, inboxCount: 4
        )
        func choice() -> NowSelector.Choice { NowSelector.select(day, now: now, calendar: calendar) }

        XCTAssertEqual(choice(), .focusRunning(focus))
        day.focus = ended
        XCTAssertEqual(choice(), .focusEnded(ended))
        day.focus = nil
        XCTAssertEqual(choice(), .event(event))
        day.events = []
        XCTAssertEqual(choice(), .dose(dose))
        day.doses = []
        XCTAssertEqual(choice(), .task(task))
        day.tasks = []
        XCTAssertEqual(choice(), .routine(routine))
        day.routines = []
        XCTAssertEqual(choice(), .allDone(finishedCount: 6))
        day.heldTaskCount = 1
        XCTAssertEqual(choice(), .nothingPlanned(inboxCount: 4), "A waiting task means the day is not done")
        day = .init(inboxCount: 4)
        XCTAssertEqual(choice(), .nothingPlanned(inboxCount: 4))
    }

    func testADoseIsAbsentWhileSensitiveCardsAreOff() {
        let dose = NowSelector.Dose(id: UUID(), scheduledAt: at(8))
        XCTAssertEqual(
            NowSelector.select(.init(doses: [dose], inboxCount: 1), now: now, calendar: calendar),
            .nothingPlanned(inboxCount: 1)
        )
    }

    func testAnEventLeadsFromHalfAnHourBeforeUntilItEnds() {
        func leads(_ start: Date, _ end: Date) -> Bool {
            NowSelector.leadEvent(in: [.init(id: "e", title: "E", startAt: start, endAt: end)], now: now) != nil
        }
        XCTAssertTrue(leads(at(10, 48), at(11)))
        XCTAssertFalse(leads(at(10, 49), at(11)))
        XCTAssertTrue(leads(at(9), at(11)))
        XCTAssertFalse(leads(at(9), at(10, 18)))
        XCTAssertFalse(leads(at(9), at(18)), "A whole-day event is a backdrop")
    }

    /// The widget reads the same tasks in another order, and must not depend on it.
    func testWidgetAndHomeWouldPickTheSameTask() throws {
        let tasks = [
            task("Archive brief", due: at(0)),
            task("Email launch notes", due: at(14)),
            task("Plan next step", due: at(0), priority: .urgent),
            task("Waiting on Sam", due: at(9), level: .mustDo, availability: .waiting),
            task("From last week", due: at(9).addingTimeInterval(-7 * 86_400)),
        ]
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "NowSelectorTests"))
        defer { defaults.removePersistentDomain(forName: "NowSelectorTests") }
        func pick(_ tasks: [PlanningTaskSummary]) -> String? {
            let pool = NowTaskPool.today(in: tasks, now: now, calendar: calendar, defaults: defaults)
            return NowSelector.leadTask(in: pool.ready, calendar: calendar)?.title
        }

        XCTAssertEqual(pick(tasks), "Email launch notes", "A time comes before a day")
        for _ in 0..<10 { XCTAssertEqual(pick(tasks.shuffled()), pick(tasks)) }

        let mustDo = tasks + [task("Pay rent", due: at(0), level: .mustDo)]
        XCTAssertEqual(pick(mustDo), "Pay rent")
        XCTAssertEqual(NowTaskPool.today(in: tasks, now: now, calendar: calendar, defaults: defaults).heldCount, 1)
    }

    /// The whole snapshot, not only the selector: what the widget lists first
    /// is what Home's Now card offers for the same tasks.
    func testWidgetSnapshotLeadsWithHomesNowTask() {
        let brief = task("Archive brief", due: at(0), priority: .urgent)
        let notes = task("Email launch notes", due: at(14))
        let late = task("From last week", due: at(9).addingTimeInterval(-7 * 86_400), priority: .urgent)
        let id = UUID()
        let planned = PlanningTaskSummary(
            id: id, title: "Planned, no deadline",
            metadata: .init(taskID: id, planningDay: PlanningDay(date: Date()), commitmentLevel: .mustDo)
        )
        // The snapshot reads the device calendar, so these days are the real ones.
        let shift = Calendar.current.startOfDay(for: Date()).timeIntervalSince(at(0))
        let plans = [brief, notes, late].map { task in
            var task = task
            task.dueDate = task.dueDate?.addingTimeInterval(shift)
            return task
        }
        let clock = Calendar.current.date(bySettingHour: 10, minute: 18, second: 0, of: Date())!

        for plans in [plans, plans + [planned]] {
            let stored = plans.map {
                // The stored priorities disagree with the plan on purpose.
                TaskDefinition(id: $0.id, title: $0.title, priority: $0.title == "Archive brief" ? .max : .low, dueDate: $0.dueDate)
            }
            let home = NowSelector.leadTask(in: NowTaskPool.today(in: plans, now: clock).ready)
            let widget = TaskListWidgetSnapshotService().buildSnapshot(tasks: stored, plans: plans, now: clock)

            XCTAssertNotNil(home)
            XCTAssertEqual(widget.focusNow.first?.id, home?.id)
            XCTAssertEqual(widget.todayTopTasks.first?.id, home?.id)
            XCTAssertEqual(widget.todayTopTasks.filter { $0.id == home?.id }.count, 1, "Listed once")
            XCTAssertEqual(widget.overdueTasks.map(\.title), ["From last week"])
        }
    }

    func testTheCardSaysOneFactAtATime() {
        let event = NowSelector.Event(id: "review", title: "Design review", startAt: at(10, 30), endAt: at(11))
        let card = HomeNow(choice: .event(event), hero: hero(.fixedCommitment, "Design review"))
        XCTAssertEqual(HomeSectionCopy.nowLabel(for: card, at: now), "Next")
        XCTAssertEqual(HomeSectionCopy.nowLabel(for: card, at: at(10, 31)), "Happening now")
        XCTAssertTrue(HomeNowFact.text(for: card, tasks: [], at: now)?.hasSuffix("in 12 min") == true)

        let session = FocusSessionV2(targetDuration: 1_500, startedAt: now)
        let focus = HomeNow(
            choice: .focusRunning(.init(sessionID: session.id, taskID: nil, hasEnded: false)),
            hero: hero(.activeFocus, "Draft update"), session: session
        )
        XCTAssertEqual(HomeNowFact.text(for: focus, tasks: [], at: now.addingTimeInterval(13 * 60)), "12 min left")

        let done = HomeNow(choice: .allDone(finishedCount: 6), hero: .init(
            id: HomeNow.allDoneID, priority: .generalFocus, title: "All done", detail: "6 of 6 today",
            primaryActionTitle: "Close the day", generatedAt: now
        ))
        XCTAssertEqual(HomeNowFact.text(for: done, tasks: [], at: now), "6 of 6 today")
        XCTAssertEqual(HomeNowAction.resolve(done.hero), .closeDay)
    }

    private func hero(_ priority: AdaptiveHeroPriority, _ title: String) -> AdaptiveHeroSnapshot {
        .init(id: "hero", priority: priority, title: title, primaryActionTitle: "Open", generatedAt: now)
    }

    private func task(
        _ title: String, due: Date, priority: FocusPriorityBand = .medium,
        level: TaskCommitmentLevel = .standard, availability: TaskAvailability = .actionable
    ) -> PlanningTaskSummary {
        let id = UUID()
        return .init(
            id: id, title: title, dueDate: due,
            metadata: .init(taskID: id, commitmentLevel: level, availability: availability), priority: priority
        )
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: hour, minute: minute))!
    }
}
