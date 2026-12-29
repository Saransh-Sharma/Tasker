import XCTest
@testable import LifeBoard

/// "Every N days" counts from the day the scheduler counts from.
final class HabitIntervalAnchorTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    func testEveryThreeDaysFollowsItsAnchor() {
        // All three phases, so no fixed epoch can agree with every one.
        for anchorDay in 1...3 {
            let due = Set(stride(from: anchorDay, through: 12, by: 3))

            let cells = HabitBoardPresentationBuilder.buildCells(
                marks: [],
                cadence: .interval(days: 3),
                referenceDate: day(12),
                dayCount: 12,
                scheduleAnchor: day(anchorDay, hour: 18),
                calendar: calendar
            )
            let drawnDue = cells.filter { $0.state == .missed || $0.state == .todayPending }
            XCTAssertEqual(Set(drawnDue.map { dayNumber($0.date) }), due, "Board, anchored on the \(anchorDay)")

            let weeks = HabitDetailCalendarBuilder.buildWeeks(
                row: row(anchor: day(anchorDay, hour: 18)), marks: [], referenceDate: day(12), dayCount: 12, calendar: calendar
            )
            let empty = weeks.flatMap(\.cells).filter { $0.state == .empty && $0.date >= day(1) }
            XCTAssertEqual(Set(empty.map { dayNumber($0.date) }), due, "Detail, anchored on the \(anchorDay)")
        }
    }

    func testDaysBeforeTheAnchorKeepTheSameRhythm() {
        let due = (1...9).filter {
            HabitBoardPresentationBuilder.shouldOccur(on: day($0), cadence: .interval(days: 3), anchor: day(8), calendar: calendar)
        }
        XCTAssertEqual(due, [2, 5, 8])
    }

    private func row(anchor: Date?) -> HabitLibraryRow {
        HabitLibraryRow(
            habitID: UUID(), title: "Water the plants", kind: .positive, trackingMode: .dailyCheckIn,
            cadence: .interval(days: 3), lifeAreaID: UUID(), lifeAreaName: "Home", isPaused: false, isArchived: false,
            currentStreak: 0, bestStreak: 0, scheduleAnchor: anchor
        )
    }

    private func day(_ number: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 8, day: number, hour: hour))!
    }

    private func dayNumber(_ date: Date) -> Int { calendar.component(.day, from: date) }
}
