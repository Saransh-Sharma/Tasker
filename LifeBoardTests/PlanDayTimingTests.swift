import XCTest
@testable import LifeBoard

/// Which tasks have a time, how much of today is left, and where old work sits.
final class PlanDayTimingTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    /// February 2026; the 24th is a Tuesday and the 31st rolls to March 3.
    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 2, day: day, hour: hour, minute: minute))!
    }

    private func day(_ value: Int) -> PlanningDay {
        PlanningDay(date: date(value), timeZone: calendar.timeZone, calendar: calendar)
    }

    private func task(
        _ title: String,
        start: Date? = nil,
        due: Date? = nil,
        planned: Int? = nil,
        minutes: Double? = nil,
        disposition: UnscheduledDisposition = .inbox
    ) -> PlanningTaskSummary {
        let id = UUID()
        return PlanningTaskSummary(
            id: id,
            title: title,
            dueDate: due,
            estimatedDuration: minutes.map { $0 * 60 },
            metadata: PlanningTaskMetadata(
                taskID: id, planningDay: planned.map { day($0) }, unscheduledDisposition: disposition
            ),
            scheduledStartAt: start,
            scheduledEndAt: start?.addingTimeInterval(1_800)
        )
    }

    private func snapshot(_ tasks: [PlanningTaskSummary], on value: Int = 24, now: Date, buffer: TimeInterval = 0) -> PlanDaySnapshot {
        let hours = Dictionary(uniqueKeysWithValues: (1...7).map {
            ($0, [WorkingHoursInterval(startMinute: 8 * 60, endMinute: 18 * 60)])
        })
        return PlanDayProjectionInputs(
            tasks: tasks,
            allBlocks: [],
            workingProfile: WorkingHoursProfile(name: "Test", intervalsByWeekday: hours, bufferDuration: buffer),
            calendarContext: .init(authorization: .notDetermined),
            calendarState: .notRequested,
            calendar: calendar,
            now: now
        ).snapshot(for: day(value))
    }

    // MARK: Day-only tasks

    private var mixed: [PlanningTaskSummary] {
        [
            task("Draft update", start: date(24), due: date(24)),
            task("Send recap", start: date(24), due: date(24)),
            task("Dentist", start: date(24, 14), due: date(24, 14))
        ]
    }

    func testDayOnlyTasksAreAnytimeNotMidnight() {
        let today = snapshot(mixed, now: date(24, 9))
        XCTAssertEqual(today.plannedTasks.count, 3, "They are still planned for the day")
        XCTAssertEqual(PlanAnytimeRow.tasks(from: today, calendar: calendar).map(\.title), ["Draft update", "Send recap"])
        XCTAssertEqual(today.plannedTasks.compactMap(\.scheduledStartAt), [date(24, 14)])

        let midnight = snapshot([task("Fireworks", start: date(24))], now: date(24, 9))
        XCTAssertEqual(midnight.plannedTasks.first?.scheduledStartAt, date(24), "A chosen midnight is a time")
    }

    /// The canvas places, and so counts, the planned tasks that have a start.
    func testOverlapCountIgnoresDayOnlyTasks() {
        func overlaps(_ tasks: [PlanningTaskSummary]) -> Int {
            let items = snapshot(tasks, now: date(24, 9)).plannedTasks.compactMap { task -> PlanCanvasColumns.Item? in
                guard let start = task.scheduledStartAt else { return nil }
                return .init(id: task.id.uuidString, title: task.title, start: start, end: start.addingTimeInterval(1_800))
            }
            return PlanCanvasColumns.overlaps(in: items).count
        }
        XCTAssertEqual(overlaps(mixed), 0)
        XCTAssertEqual(overlaps(mixed + [task("Call mom", start: date(24, 14, 15))]), 1)
    }

    // MARK: Open time

    func testHeaderAndCanvasBothCountFromNow() {
        let today = snapshot([], now: date(24, 10, 8))
        let open = today.freeWindows.upcoming(now: date(24, 10, 8), minimum: 0).reduce(0) { $0 + $1.duration }
        XCTAssertEqual(open, 7.75 * 3_600)
        XCTAssertEqual(today.capacity.remainingKnownCapacity, open)
    }

    func testOtherDaysCountWholeAndAnEveningHasHoursButNoneLeft() {
        XCTAssertEqual(snapshot([], on: 25, now: date(24, 10, 8)).capacity.remainingKnownCapacity, 10 * 3_600)
        let evening = snapshot([], now: date(24, 20)).capacity
        XCTAssertEqual(PlanCapacityCopy.openLabel(evening), "0 min open")
    }

    func testBufferStillComesOffWhatIsLeft() {
        XCTAssertEqual(snapshot([], now: date(24, 10, 8), buffer: 1_800).capacity.remainingKnownCapacity, 7.25 * 3_600)
    }

    // MARK: Backlog groups

    func testBacklogGroupsByDayThenDeadlineAndSplitsOffEarlierWork() {
        let tasks = [
            task("Two weeks old", start: date(10), due: date(10)),
            task("Past deadline", due: date(20)),
            task("Today", planned: 24),
            task("Due Friday", due: date(27)),
            task("Next week", planned: 31),
            task("No date"),
            task("Someday", due: date(20), disposition: .someday)
        ]
        let groups = PlanBacklogGrouping.groups(tasks, now: date(24, 9), calendar: calendar)
        let sections = PlanBacklogGrouping.sections(groups, now: date(24, 9), calendar: calendar)
        XCTAssertEqual(sections.map(\.id), [.earlier, .group(.inbox), .group(.thisWeek), .group(.nextWeek), .group(.someday)])
        XCTAssertEqual(sections.map { $0.tasks.map(\.title) }, [
            ["Two weeks old", "Past deadline"], ["No date"], ["Today", "Due Friday"], ["Next week"], ["Someday"]
        ])
    }
}
