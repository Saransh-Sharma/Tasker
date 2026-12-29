import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// A planned day off is a date, wherever the person is by then.
final class HabitDaysOffTests: XCTestCase {
    func testADayOffSurvivesATimeZoneChange() throws {
        let habit = HabitLoggingFixture.habit(createdAt: day(1, in: "Asia/Kolkata"))
        // Picked at home, stored, then read back after flying west.
        let picked = HabitResiliencePolicy(
            habitID: habit.id,
            offDays: [PlanningDay(year: 2026, month: 8, day: 4, timeZoneIdentifier: "Asia/Kolkata")]
        )
        let stored = try JSONDecoder().decode(HabitResiliencePolicy.self, from: JSONEncoder().encode(picked))

        for zone in ["Asia/Kolkata", "America/Los_Angeles", "Pacific/Auckland"] {
            let days = HabitRunBuilder.days(
                for: habit,
                occurrences: (3...5).map { number in
                    HabitLoggingFixture.occurrence(of: habit, on: day(number, in: zone), number == 4 ? .missed : .completed)
                },
                policy: stored, referenceDate: day(5, in: zone), calendar: calendar(zone)
            )
            XCTAssertEqual(days.map(\.day), [.done, .off, .done], zone)
        }
    }

    func testAVacationKeepsItsFirstAndLastDay() {
        let trip = HabitVacationRange(
            startDay: PlanningDay(year: 2026, month: 8, day: 30, timeZoneIdentifier: "Asia/Kolkata"),
            endDay: PlanningDay(year: 2026, month: 9, day: 2, timeZoneIdentifier: "Asia/Kolkata")
        )
        let policy = HabitResiliencePolicy(habitID: UUID(), vacationRanges: [trip])
        func isOff(_ month: Int, _ day: Int) -> Bool {
            // "America" sorts before "Asia", which used to drop the first day.
            policy.isDayOff(PlanningDay(year: 2026, month: month, day: day, timeZoneIdentifier: "America/New_York"))
        }

        XCTAssertFalse(isOff(8, 29))
        XCTAssertTrue(isOff(8, 30))
        XCTAssertTrue(isOff(9, 2))
        XCTAssertFalse(isOff(9, 3))
    }

    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func day(_ number: Int, in zone: String) -> Date {
        calendar(zone).date(from: DateComponents(year: 2026, month: 8, day: number, hour: 12))!
    }
}
