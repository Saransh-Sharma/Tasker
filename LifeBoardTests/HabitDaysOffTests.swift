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

    /// A day picked at home can be taken back after flying west.
    func testADayOffCanBeTakenBackInAnotherTimeZone() async throws {
        let track = try await TrackTestRepository.makePair().track
        let writer = HabitDaysOffWriter(repository: track)
        let habitID = UUID()
        func picked(_ day: Int, _ zone: String) -> PlanningDay {
            PlanningDay(year: 2026, month: 8, day: day, timeZoneIdentifier: zone)
        }
        try await writer.save([picked(4, "Asia/Kolkata"), picked(5, "Asia/Kolkata")], for: habitID)

        try await writer.change(
            adding: [picked(6, "America/Los_Angeles")], removing: [picked(4, "America/Los_Angeles")], for: [habitID]
        )

        let stored = try await track.fetchHabitResiliencePolicies()
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.offDays.map(\.day).sorted(), [5, 6])
    }

    func testDaysOffForEveryHabitKeepEachHabitsOwn() async throws {
        let fixture = try await HabitTimeOffFixture(titles: ["Read", "Run"])
        let (read, run) = (fixture.ids[0], fixture.ids[1])
        func day(_ number: Int) -> PlanningDay {
            PlanningDay(year: 2027, month: 1, day: number, timeZoneIdentifier: TimeZone.current.identifier)
        }
        try await fixture.store.changeDaysOff(adding: [day(4)], removing: [], for: .habit(read))
        try await fixture.store.changeDaysOff(adding: [day(5)], removing: [], for: .all)

        let shared = try await fixture.store.status(of: .all).daysOff
        XCTAssertEqual(shared.map(\.day), [5], "Only the days every habit has off")
        let ofRead = try await fixture.store.status(of: .habit(read)).daysOff
        XCTAssertEqual(ofRead.map(\.day).sorted(), [4, 5])

        try await fixture.store.changeDaysOff(adding: [], removing: [day(5)], for: .all)
        let left = try await fixture.store.status(of: .habit(read)).daysOff
        XCTAssertEqual(left.map(\.day), [4])
        let ofRun = try await fixture.store.status(of: .habit(run)).daysOff
        XCTAssertTrue(ofRun.isEmpty)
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
