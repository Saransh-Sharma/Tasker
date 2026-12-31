import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// The welcome-back habit line, read from stored habits the way the card does.
final class WelcomeBackHabitLineTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12))!

    private func date(_ daysAgo: Int) -> Date { Calendar.current.date(byAdding: .day, value: -daysAgo, to: now)! }

    private func line(shownUp: Int, away: Int) async throws -> String? {
        let created = date(shownUp + away)
        let habit = HabitDefinitionRecord(
            id: UUID(), lifeAreaID: UUID(), title: "Read", habitType: "check_in", kindRaw: HabitKind.positive.rawValue,
            trackingModeRaw: HabitTrackingMode.dailyCheckIn.rawValue, createdAt: created, updatedAt: created
        )
        // The days away were made ahead of time and are still open.
        let occurrences = (0...(shownUp + away)).map { daysAgo in
            OccurrenceDefinition(
                id: UUID(), occurrenceKey: "k\(daysAgo)", scheduleTemplateID: UUID(), sourceType: .habit, sourceID: habit.id,
                scheduledAt: date(daysAgo), state: daysAgo > away ? .completed : .pending, isGenerated: true,
                createdAt: created, updatedAt: created
            )
        }
        let reader = HabitRunReader(
            habitRepository: HabitMemoryStore([habit]), occurrenceRepository: OccurrenceMemoryStore(occurrences),
            policies: nil, weekStartsOn: { .monday }
        )
        return try await WelcomeBackHabitLine.load(from: reader, now: now)
    }

    func testAWeekAwayOffersTheOldStreakBack() async throws {
        let line = try await line(shownUp: 14, away: 7)
        XCTAssertEqual(line, "Read · 2 days in a row reconnects 14")
    }

    func testNoEndedStreakMeansNoLine() async throws {
        let line = try await line(shownUp: 14, away: 1)
        XCTAssertNil(line)
    }
}
