import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Days off picked before a habit exists are kept in its draft, then stored.
@MainActor
final class HabitDaysOffDraftTests: XCTestCase {
    private let days: Set<PlanningDay> = [
        PlanningDay(year: 2027, month: 1, day: 4, timeZoneIdentifier: TimeZone.current.identifier),
        PlanningDay(year: 2027, month: 1, day: 5, timeZoneIdentifier: TimeZone.current.identifier),
    ]

    func testTheDraftHoldsTheDaysUntilReset() {
        let composer = HabitEditorFixture().composer()
        composer.draft.daysOff = days
        XCTAssertEqual(composer.daysOff, days)
        XCTAssertEqual(composer.draft.daysOff, days)
        XCTAssertTrue(composer.hasUnsavedChanges)

        composer.resetForm()
        XCTAssertTrue(composer.daysOff.isEmpty)
    }

    func testTheCalendarReadsBackTheSameDays() {
        XCTAssertEqual(HabitDaysOffSection.days(from: HabitDaysOffSection.components(of: days)), days)
    }

    func testDoneStoresThemOnceEvenWhenTriedAgain() async throws {
        let track = try await TrackTestRepository.makePair().track
        let writer = HabitDaysOffWriter(repository: track)
        let habitID = UUID()

        try await writer.save([], for: habitID)
        let none = try await track.fetchHabitResiliencePolicies()
        XCTAssertTrue(none.isEmpty, "Nothing picked, nothing stored")

        try await writer.save(days, for: habitID)
        try await writer.save(days, for: habitID)
        let stored = try await track.fetchHabitResiliencePolicies()
        XCTAssertEqual(stored.map(\.habitID), [habitID])
        XCTAssertEqual(stored.first?.offDays, days)
        XCTAssertEqual(days.allSatisfy { stored.first?.isDayOff($0) == true }, true)
    }
}
