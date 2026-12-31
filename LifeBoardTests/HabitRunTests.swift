import Foundation
import LifeBoardDomain
import XCTest

final class HabitRunTests: XCTestCase {
    private func days(_ count: Int, miss: [Int] = [], off: [Int] = [], small: [Int] = []) -> [HabitRun.Entry] {
        (1...count).map { number in
            let day: HabitRunDay = miss.contains(number) ? .notDone
                : off.contains(number) ? .off
                : small.contains(number) ? .small
                : .done
            return .init(number: number, day: day)
        }
    }

    func testLongRunIsNotCappedByAnyWindow() {
        XCTAssertEqual(HabitRun.daily(days(400)).current, 400)
    }

    func testDaysOffKeepTheRunWithoutExtendingIt() {
        XCTAssertEqual(HabitRun.daily(days(40, off: Array(26...30))).current, 35)
    }

    func testTwoMissesAreCoveredAndSevenShowUpsEarnOneBack() {
        let run = HabitRun.daily(days(28, miss: [9, 17, 25]))
        XCTAssertEqual(run.current, 25)
        XCTAssertEqual(run.covered, [9, 17, 25])
        XCTAssertLessThanOrEqual(run.coversLeft, HabitRun.maximumCover)
    }

    func testRunReconnectsAfterAGapOfUpToAWeek() {
        XCTAssertEqual(HabitRun.daily(days(28, miss: Array(20...24))).current, 23)
        XCTAssertEqual(HabitRun.daily(days(30, miss: Array(11...19))).current, 21, "Seven uncovered days still reconnect")
        XCTAssertEqual(HabitRun.daily(days(34, miss: Array(11...20))).current, 14, "Eight do not")
    }

    func testSecondReconnectWithinThirtyDaysIsRefused() {
        XCTAssertEqual(HabitRun.daily(days(60, miss: Array(11...15) + Array(26...30))).current, 30)
    }

    func testEveryOtherDayIsNotAStreak() {
        XCTAssertEqual(HabitRun.daily(days(28, miss: Array(stride(from: 3, through: 27, by: 2)))).current, 1)
    }

    func testOpenDayIsNeutralAndSmallDaysCount() {
        XCTAssertEqual(HabitRun.daily(days(10) + [.init(number: 11, day: .pending)]).current, 10)
        XCTAssertEqual(HabitRun.daily(days(10, small: [4, 9])).current, 10)
    }

    func testTotalShownUpNeverFallsAndBestSurvivesABreak() {
        XCTAssertEqual(HabitRun.daily(days(28, miss: [28])).shownUp, 27)
        XCTAssertEqual(HabitRun.daily(days(60, miss: Array(31...45))).best, 30)
    }

    func testQuitHabitSlipIsNeverCovered() {
        let run = HabitRun.daily(days(12, miss: [10]), allowsCover: false)
        XCTAssertEqual(run.current, 2)
        XCTAssertEqual(run.best, 9)
        XCTAssertTrue(run.covered.isEmpty)
    }

    func testWeekdayHabitMeasuresTheGapInCalendarDays() {
        // Mondays only, so three misses in a row span three weeks.
        var mondays = (0..<10).map { HabitRun.Entry(number: $0 * 7, day: .done) }
        for index in 4...7 { mondays[index] = .init(number: index * 7, day: .notDone) }
        XCTAssertEqual(HabitRun.daily(mondays).current, 2, "Two weeks away is longer than a week")
    }

    func testWeeklyGoalJudgesWholeWeeks() {
        XCTAssertEqual(HabitRun.periodic([3, 4, 3, 1].map { .init(showUps: $0, goal: 3) }, firstIsPartial: false).current, 11)
        XCTAssertEqual(HabitRun.periodic([3, 2, 3, 3].map { .init(showUps: $0, goal: 3) }, firstIsPartial: false).current, 6)
        XCTAssertEqual(HabitRun.periodic([1, 3, 3, 0].map { .init(showUps: $0, goal: 3) }, firstIsPartial: true).current, 7)
    }

    func testDayNumbersNeverSkipWhereClocksChangeAtMidnight() throws {
        for zone in ["America/Santiago", "Africa/Cairo", "Asia/Beirut", "Atlantic/Azores", "Asia/Kolkata", "America/New_York"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
            let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12)))
            let numbers = try (0..<366).map { offset in
                HabitRun.dayNumber(
                    for: calendar.startOfDay(for: try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: start))),
                    calendar: calendar
                )
            }
            XCTAssertTrue(zip(numbers, numbers.dropFirst()).allSatisfy { $1 - $0 == 1 }, zone)
        }
    }

    func testRandomHistoriesKeepTheInvariants() {
        for _ in 0..<2_000 {
            let entries = (1...Int.random(in: 1...200)).map { number in
                HabitRun.Entry(number: number, day: [.done, .done, .small, .notDone, .off].randomElement() ?? .done)
            }
            let run = HabitRun.daily(entries)
            XCTAssertEqual(run.shownUp, entries.filter { $0.day == .done || $0.day == .small }.count)
            XCTAssertGreaterThanOrEqual(run.best, run.current)
            XCTAssertLessThanOrEqual(run.current, run.shownUp)
            XCTAssertTrue((0...HabitRun.maximumCover).contains(run.coversLeft))
        }
    }
}
