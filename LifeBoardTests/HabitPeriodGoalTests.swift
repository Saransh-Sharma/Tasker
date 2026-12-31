import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class HabitPeriodGoalTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        calendar.firstWeekday = 2
        return calendar
    }()
    private let goal = HabitPeriodGoal(HabitTargetConfig(target: .quota(count: 3, period: .week)))!

    func testOnlyWeeklyAndMonthlyGoalsArePeriodGoals() {
        XCTAssertNil(HabitPeriodGoal(nil))
        XCTAssertNil(HabitPeriodGoal(HabitTargetConfig(target: .quota(count: 8, period: .day))))
        XCTAssertNotNil(HabitPeriodGoal(HabitTargetConfig(target: .quota(count: 12, period: .month))))
    }

    /// Monday 3 to Sunday 9 August 2026.
    func testProgressCountsThisWeekOnly() {
        let done = [2, 3, 5].map { mark($0, .success) }
        XCTAssertEqual(goal.daysDone(in: done, on: day(6), calendar: calendar), 2, "Sunday the 2nd was last week")
        XCTAssertEqual(goal.progressText(done: 2), "2 of 3 this week")
    }

    func testQuietDaysOnTheBoardAreNotMisses() {
        let marks = [mark(3, .success), mark(4, .none), mark(5, .success), mark(6, .failure), mark(7, .none)]
        func missed(_ goal: HabitPeriodGoal?) -> Int {
            HabitBoardPresentationBuilder.buildCells(
                marks: marks, cadence: .daily(), referenceDate: day(7), dayCount: 5, periodGoal: goal, calendar: calendar
            ).filter { $0.state == .missed }.count
        }
        XCTAssertEqual(missed(nil), 2)
        XCTAssertEqual(missed(goal), 0)
    }

    func testAWeekCountsAgainstTheGoalOnlyByWhatItFellShort() {
        let met = [3, 5, 7].map { mark($0, .success) } + [4, 6, 8, 9].map { mark($0, .none) }
        XCTAssertTrue(goal.shortfallDays(in: met, now: day(10), calendar: calendar).isEmpty)
        let short = [3].map { mark($0, .success) } + [4, 5, 6, 7, 8, 9].map { mark($0, .none) }
        XCTAssertEqual(goal.shortfallDays(in: short, now: day(10), calendar: calendar), [day(8), day(9)])
        XCTAssertTrue(goal.shortfallDays(in: short, now: day(9), calendar: calendar).isEmpty, "The week is still open")
    }

    func testCardSaysHowTheWeekIsGoing() {
        let status = HomeHabitCopy.status(
            kind: .buildCheckIn, isDoneToday: false, slippedToday: false, cleanDays: 0, amount: nil,
            period: .init(text: goal.progressText(done: 1), isMet: false)
        )
        XCTAssertEqual(status, "1 of 3 this week")
    }

    private func day(_ number: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 8, day: number))! }
    private func mark(_ number: Int, _ state: HabitDayState) -> HabitDayMark { HabitDayMark(date: day(number), state: state) }
}
