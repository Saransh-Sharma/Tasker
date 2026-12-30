import LifeBoardDomain
import XCTest
@testable import LifeBoard

@MainActor
final class SomedayDeadlineTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: .init(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    private func task(_ title: String, due: Date, minutes: Int = 45) -> PlanningTaskSummary {
        let id = UUID()
        return .init(
            id: id, title: title, dueDate: due, estimatedDuration: TimeInterval(minutes * 60),
            metadata: .init(taskID: id, unscheduledDisposition: .someday)
        )
    }

    func testLegacyDeadlineCopiedIntoStartTimeDoesNotCountAsAPlan() {
        let due = at(6, 13)
        let id = UUID()
        let metadata = PlanningTaskMetadata(taskID: id, unscheduledDisposition: .someday)
        let item = PlanningTaskSummary(id: id, title: "Passport", dueDate: due, metadata: metadata,
                                       scheduledStartAt: due, scheduledEndAt: at(6, 14))
        let waiting = TodaysOpenTasks.unplannedDeadlines(in: [item], through: at(7), calendar: calendar)
        XCTAssertEqual(waiting.map(\.id), [id])
        XCTAssertTrue(TodaysOpenTasks.all(in: [item], on: at(6), calendar: calendar).isEmpty)
        var movable = MovableTask(planning: metadata, state: .init(dueDate: due, scheduledStartAt: due))
        XCTAssertTrue(movable.rests(as: .someday, calendar: calendar))
        movable.state.scheduledStartAt = at(6, 10)
        XCTAssertFalse(movable.rests(as: .someday, calendar: calendar))
        let timed = PlanningTaskSummary(id: id, title: "Passport", dueDate: due, metadata: metadata,
                                       scheduledStartAt: at(6, 10), scheduledEndAt: at(6, 11))
        XCTAssertEqual(TodaysOpenTasks.all(in: [timed], on: at(6), calendar: calendar).map(\.id), [id])
    }

    func testOneHourOfWorkAndASeparateDeadlineAcrossTheDailyLoop() {
        let friday = at(6, 9)
        let passport = task("Renew passport", due: at(6, 16))
        let work = [25, 35].map { minutes in
            var item = task("Draft \(minutes)", due: at(6), minutes: minutes)
            item.metadata.unscheduledDisposition = .inbox
            item.metadata.planningDay = PlanningDay(date: friday, timeZone: calendar.timeZone, calendar: calendar)
            return item
        }
        var planned = passport
        planned.metadata.unscheduledDisposition = .inbox
        planned.metadata.planningDay = work[0].metadata.planningDay
        for item in [passport, planned, passport] {
            let all = work + [item, item]
            let isWaiting = item.metadata.unscheduledDisposition == .someday
            let agenda = HomeTaskAgendaProjection.build(tasks: all, selectedDate: friday, now: friday, calendar: calendar)
            let tasks = TodaysOpenTasks.all(in: all, on: friday, calendar: calendar)
            XCTAssertEqual(tasks, agenda.dueTasks)
            XCTAssertEqual(tasks.count, isWaiting ? 2 : 3)
            XCTAssertEqual(SlippingDay.work(in: tasks), isWaiting ? 3_600 : 6_300)
            XCTAssertEqual(agenda.unplannedDeadlines.map(\.id), isWaiting ? [item.id] : [])
            XCTAssertTrue(Set(agenda.unplannedDeadlines.map(\.id)).isDisjoint(with: tasks.map(\.id)))
            XCTAssertEqual(NowTaskPool.today(in: all, now: friday, calendar: calendar).ready.count, tasks.count)
            XCTAssertEqual(HomeDayFacts.openTasks(in: all, plan: nil, now: friday, calendar: calendar), tasks)
        }
    }

    func testDeadlineSurvivesMidnightAndTheShortDayWithoutEnteringEarlierWork() {
        let item = task("Passport", due: at(6, 16))
        for moment in [at(6, 23, 59), at(7), at(7, 1), at(7, 2, 59), at(7, 3), at(9)] {
            let due = TodaysOpenTasks.unplannedDeadlines(in: [item], through: moment, calendar: calendar)
            XCTAssertEqual(due, [item])
            XCTAssertTrue(TodaysOpenTasks.all(in: [item], on: moment, calendar: calendar).isEmpty)
            XCTAssertFalse(FromEarlier.includes(item, now: moment, calendar: calendar))
            XCTAssertEqual(PlanBacklogGrouping.groups([item], now: moment, calendar: calendar)[.someday], [item])
        }
        XCTAssertTrue(TodaysOpenTasks.unplannedDeadlines(in: [item], through: at(5, 23), calendar: calendar).isEmpty)
        var tokyo = calendar
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        XCTAssertTrue(TodaysOpenTasks.unplannedDeadlines(in: [item], through: at(6, 1), calendar: tokyo).isEmpty)
        XCTAssertEqual(HomeDeadlineFacts(due: at(6, 16), now: at(6, 21), calendar: calendar).label, "Due today")
        XCTAssertEqual(HomeDeadlineFacts(due: at(6, 16), now: at(7), calendar: calendar).label, "Due yesterday")
        XCTAssertEqual(HomeDeadlineFacts(due: at(6), now: at(9), calendar: calendar).label, "Due Mar 6")
        XCTAssertNil(HomeDeadlineFacts(due: at(6), now: at(6), calendar: calendar).time)
    }

    func testOrderByNextActualTimeThenOldestThenUntimed() {
        let tasks = [
            task("Today", due: at(6)), task("Parking", due: at(2)), task("Quote", due: at(6, 10)),
            task("Expenses", due: at(6, 14)), task("Book", due: at(5)), task("Tomorrow", due: at(7))
        ]
        func titles(_ hour: Int, _ minute: Int = 0) -> [String] {
            let now = at(6, hour, minute)
            let due = TodaysOpenTasks.unplannedDeadlines(in: tasks.shuffled(), through: now, calendar: calendar)
            return HomeDeadlineOrder.ordered(due, now: now, calendar: calendar).map(\.title)
        }
        XCTAssertEqual(titles(9), ["Quote", "Expenses", "Parking", "Book", "Today"])
        XCTAssertEqual(titles(10, 1), ["Expenses", "Parking", "Book", "Quote", "Today"])
        XCTAssertEqual(titles(15), ["Parking", "Book", "Quote", "Expenses", "Today"])
    }

    func testIneligibleDispositionsAndRemovedDatesLeaveTheStack() {
        var item = task("Passport", due: at(6))
        for disposition in [UnscheduledDisposition.archived, .deleted, .reference, .inbox] {
            item.metadata.unscheduledDisposition = disposition
            XCTAssertTrue(TodaysOpenTasks.unplannedDeadlines(in: [item], through: at(6), calendar: calendar).isEmpty)
        }
        item.metadata.unscheduledDisposition = .someday
        item.dueDate = nil
        XCTAssertTrue(TodaysOpenTasks.unplannedDeadlines(in: [item], through: at(6), calendar: calendar).isEmpty)
    }
}
