import LifeBoardContracts
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// The day widget: the same task as Home's Now card, and text that stays true
/// while the app does not run.
@MainActor
final class NextTaskSelectorTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()
    /// Tuesday, 7:00 AM.
    private var now: Date { at(7) }

    func testWidgetAndHomePickTheSameTask() throws {
        let defaults = try testDefaults()
        let tasks = [
            task("Archive brief", due: at(0), priority: .urgent),
            task("Call the bank", due: at(15)),
            task("Write proposal", due: at(9)),
            task("Waiting on Sam", due: at(8), level: .mustDo, availability: .waiting),
            task("From last week", due: at(9, day: -7), priority: .urgent),
            task("Pack", due: at(8, day: 1)),
        ]
        for tasks in [tasks, Array(tasks.reversed()), tasks + [task("Pay rent", due: at(0), level: .mustDo)]] {
            for day in 0...1 {
                let moment = day == 0 ? now : at(0, day: day)
                let pool = NowTaskPool.today(in: tasks, now: moment, calendar: calendar, defaults: defaults)
                let home = NowSelector.select(
                    .init(tasks: pool.ready, heldTaskCount: pool.heldCount), now: moment, calendar: calendar
                )
                guard case .task(let homeTask) = home else { return XCTFail("Home offers a task") }

                let widget = try snapshot(tasks, defaults: defaults).days[day]
                XCTAssertEqual(widget.lead?.id, homeTask.id)
                XCTAssertEqual(widget.lead?.title, homeTask.title)
            }
        }
    }

    // MARK: The four states

    func testBeforeAnythingIsDoneTheTaskIsFirstAndThenNext() throws {
        let tasks = [task("Write proposal", due: at(9)), task("Call the bank", due: at(15))]

        let morning = try XCTUnwrap(moments(try snapshot(tasks)).first)
        XCTAssertEqual(line(morning.state), "First · Write proposal · 9:00 AM")

        let later = try XCTUnwrap(moments(try snapshot([tasks[1]], finished: 1)).first)
        XCTAssertEqual(line(later.state), "Next · Call the bank · 3:00 PM")
    }

    func testATaskWithoutATimeSaysNone() throws {
        let day = try XCTUnwrap(moments(try snapshot([task("Archive brief", due: at(0))])).first)
        XCTAssertEqual(line(day.state), "First · Archive brief")
    }

    func testWithNothingToStartItSaysHowMuchIsPlanned() throws {
        let held = (0..<4).map {
            task("Held \($0)", due: at(9 + $0), estimate: 80 * 60, availability: .waiting)
        }
        let day = try XCTUnwrap(moments(try snapshot(held)).first)
        XCTAssertEqual(line(day.state), "4 planned · 5h 20m")

        XCTAssertEqual(line(try XCTUnwrap(moments(try snapshot([])).first).state), "Nothing planned")
        XCTAssertEqual(line(try XCTUnwrap(moments(try snapshot([], finished: 5)).first).state), "All done · 5 of 5 today")
    }

    func testAClosedDaySaysTomorrowUntilMidnight() throws {
        let tasks = [task("Left over", due: at(15))] + (0..<3).map { task("Later \($0)", due: at(9 + $0, day: 1)) }
        let evening = at(21, 10)
        let entries = moments(try snapshot(tasks, finished: 4, isClosed: true), at: evening)

        XCTAssertEqual(entries.first?.date, evening)
        XCTAssertEqual(line(try XCTUnwrap(entries.first).state), "Tomorrow · 3 planned")
        XCTAssertEqual(entries.dropFirst().first?.date, at(0, day: 1))
        XCTAssertEqual(line(try XCTUnwrap(entries.dropFirst().first).state), "First · Later 0 · 9:00 AM")
    }

    // MARK: The timeline

    func testOneTimelineCoversTheWeekAndThenAsksForTheApp() throws {
        let entries = moments(try snapshot([task("Pack", due: at(8, day: 2))], finished: 2))
        XCTAssertEqual(entries.map(\.date), [now] + (1...7).map { at(0, day: $0) })
        XCTAssertEqual(line(entries[0].state), "All done · 2 of 2 today")
        XCTAssertEqual(line(entries[1].state), "Nothing planned", "What was done belongs to its own day")
        XCTAssertEqual(line(entries[2].state), "First · Pack · 8:00 AM")
        XCTAssertEqual(entries.last?.state, .unknown)
    }

    func testATimelineRebuiltDaysLaterStartsFromThatDay() throws {
        let stored = try snapshot([task("Pack", due: at(8, day: 2))], finished: 2, isClosed: true)
        let entries = moments(stored, at: at(10, day: 2))
        XCTAssertEqual(line(try XCTUnwrap(entries.first).state), "First · Pack · 8:00 AM")
        XCTAssertEqual(moments(stored, at: at(10, day: 9)).map(\.state), [.unknown])
        XCTAssertEqual(
            DayPlanWidgetTimeline.moments(now: now, snapshot: nil, calendar: calendar).map(\.state), [.unknown]
        )
    }

    /// The phone is locked: counts, never a title.
    func testALockedPhoneGetsCounts() throws {
        let tasks = [task("Write proposal", due: at(9), estimate: 3_600), task("Call the bank", due: at(15))]
        for moment in moments(try snapshot(tasks)) {
            XCTAssertNil(DayPlanWidgetCopy(moment.lockedState).title)
        }
        XCTAssertEqual(line(try XCTUnwrap(moments(try snapshot(tasks)).first).lockedState), "2 planned · 1h")
    }

    func testTheSnapshotSurvivesItsFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent(AppGroupConstants.dayPlanWidgetFileName)

        XCTAssertNil(DayPlanWidgetSnapshot.load(from: url))
        let stored = try snapshot([task("Write proposal", due: at(9))])
        XCTAssertTrue(stored.save(to: url))
        XCTAssertEqual(DayPlanWidgetSnapshot.load(from: url), stored)
    }

    // MARK: Helpers

    /// Built the way the app builds it.
    private func snapshot(
        _ tasks: [PlanningTaskSummary], finished: Int = 0, isClosed: Bool = false, defaults: UserDefaults? = nil
    ) throws -> DayPlanWidgetSnapshot {
        let defaults = try defaults ?? testDefaults()
        return DayPlanWidgetSnapshot.make(now: now, finishedToday: finished, isClosed: isClosed, calendar: calendar) {
            .init(
                ready: NowTaskPool.today(in: tasks, now: $0, calendar: calendar, defaults: defaults).ready,
                estimates: TodaysOpenTasks.all(in: tasks, on: $0, calendar: calendar).map(\.estimatedDuration)
            )
        }
    }

    private func moments(_ snapshot: DayPlanWidgetSnapshot, at date: Date? = nil) -> [DayPlanWidgetTimeline.Moment] {
        DayPlanWidgetTimeline.moments(now: date ?? now, snapshot: snapshot, calendar: calendar)
    }

    /// Times and lengths are written with narrow or fixed spaces.
    private func line(_ state: DayPlanWidgetState) -> String {
        DayPlanWidgetCopy(state, locale: locale, timeZone: calendar.timeZone).line
            .replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{A0}", with: " ")
    }

    private func testDefaults() throws -> UserDefaults {
        let suite = "NextTaskSelectorTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 9, day: 22 + day, hour: hour, minute: minute))!
    }

    private func task(
        _ title: String, due: Date, estimate: TimeInterval? = nil, priority: FocusPriorityBand = .medium,
        level: TaskCommitmentLevel = .standard, availability: TaskAvailability = .actionable
    ) -> PlanningTaskSummary {
        let id = UUID()
        return PlanningTaskSummary(
            id: id, title: title, dueDate: due, estimatedDuration: estimate,
            metadata: .init(taskID: id, commitmentLevel: level, availability: availability), priority: priority
        )
    }
}
