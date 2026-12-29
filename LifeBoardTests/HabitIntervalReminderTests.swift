import UserNotifications
import XCTest
@testable import LifeBoard

/// "Every 3 days" reminds on the days it is due, one dated reminder each.
final class HabitIntervalReminderTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    func testNextFourDatesAndNoneTodayWhenDone() {
        // Anchored on the 1st: due on the 4th, 7th, 10th, 13th and 16th.
        let morning = day(4, hour: 8)
        XCTAssertEqual(dates(row(), now: morning), [4, 7, 10, 13].map { day($0, hour: 9, minute: 30) })

        let done = row(today: HabitDayMark(date: day(4), state: .success))
        XCTAssertEqual(dates(done, now: morning), [7, 10, 13, 16].map { day($0, hour: 9, minute: 30) })

        let open = row(today: HabitDayMark(date: day(4), state: .none))
        XCTAssertEqual(dates(open, now: morning).first, day(4, hour: 9, minute: 30))
    }

    func testTodayIsLeftOutOnceItsTimeHasPassed() {
        XCTAssertEqual(dates(row(), now: day(4, hour: 10)).first, day(7, hour: 9, minute: 30))
    }

    func testDatedRemindersFireOnceAndCanBeCancelled() {
        let habit = row()
        let requests = HabitReminderPolicy.requests(for: habit, now: day(4, hour: 8), calendar: calendar)
        let trigger = requests[1].trigger(calendar: calendar)

        XCTAssertFalse(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.day, 7)
        XCTAssertEqual(trigger.dateComponents.hour, 9)
        XCTAssertEqual(trigger.dateComponents.minute, 30)
        let known = Set(HabitReminderPolicy.identifiers(for: habit.habitID))
        XCTAssertTrue(requests.allSatisfy { known.contains($0.identifier) })
    }

    func testWithoutAnAnchorNothingIsGuessed() {
        XCTAssertTrue(dates(row(anchored: false), now: day(4, hour: 8)).isEmpty)
    }

    private func dates(_ row: HabitLibraryRow, now: Date) -> [Date] {
        HabitReminderPolicy.requests(for: row, now: now, calendar: calendar).compactMap(\.date)
    }

    private func row(today: HabitDayMark? = nil, anchored: Bool = true) -> HabitLibraryRow {
        HabitLibraryRow(
            habitID: UUID(), title: "Water the plants", kind: .positive, trackingMode: .dailyCheckIn,
            cadence: .interval(days: 3), lifeAreaID: nil, lifeAreaName: "Home", isPaused: false, isArchived: false,
            currentStreak: 0, bestStreak: 0, last14Days: today.map { [$0] } ?? [],
            reminderWindowStart: "09:30", scheduleAnchor: anchored ? day(1, hour: 18) : nil
        )
    }

    private func day(_ number: Int, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 8, day: number, hour: hour, minute: minute))!
    }
}
