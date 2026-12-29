import LifeBoardContracts
import XCTest
@testable import LifeBoard

/// A habit logged on the Watch counts like one logged here, whenever it arrives.
final class HabitWatchLogTests: XCTestCase {
    private let calendar = Calendar.current

    func testAWatchLogRecountsTheStreak() async throws {
        let habit = HabitLoggingFixture.habit(createdAt: noon(daysAgo: 1))
        let today = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 0), .pending)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [
            HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 1), .completed), today
        ])

        try await apply(command(for: today, habit: habit, madeAt: Date()), to: fixture)

        XCTAssertEqual(fixture.occurrences.all.first { $0.id == today.id }?.state, .completed)
        XCTAssertEqual(fixture.habits.all.first?.streakCurrent, 2)
    }

    func testALateLogCountsForTheDayItWasMade() async throws {
        let habit = HabitLoggingFixture.habit(createdAt: noon(daysAgo: 1))
        let yesterday = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 1), .missed)
        let today = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 0), .pending)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [yesterday, today])
        let late = command(for: yesterday, habit: habit, madeAt: noon(daysAgo: 1))

        XCTAssertLessThan(late.expiresAt, Date())
        XCTAssertTrue(late.isWorthApplying(given: [snapshot(today, habit: habit, .unresolved)]), "Yesterday is not in today’s snapshot")
        try await apply(late, to: fixture)

        XCTAssertEqual(fixture.occurrences.all.first { $0.id == yesterday.id }?.state, .completed)
        XCTAssertEqual(fixture.occurrences.all.first { $0.id == today.id }?.state, .pending)
    }

    func testASettledDayIsLeftAlone() async throws {
        let habit = HabitLoggingFixture.habit(createdAt: noon(daysAgo: 0))
        let skipped = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 0), .skipped)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [skipped])
        let log = command(for: skipped, habit: habit, madeAt: Date())

        XCTAssertFalse(log.isWorthApplying(given: [snapshot(skipped, habit: habit, .skipped)]))
        try await apply(log, to: fixture)
        XCTAssertEqual(fixture.occurrences.all.first?.state, .skipped)
    }

    private func apply(_ command: BehaviorOccurrenceActionCommand, to fixture: HabitLoggingFixture) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            fixture.resolve.execute(watchCommand: command) { continuation.resume(with: $0) }
        }
    }

    private func command(for occurrence: OccurrenceDefinition, habit: HabitDefinitionRecord, madeAt date: Date) -> BehaviorOccurrenceActionCommand {
        BehaviorOccurrenceActionCommand(
            occurrenceID: occurrence.id, behaviorID: habit.id, action: .complete,
            createdAt: date, expiresAt: date.addingTimeInterval(15 * 60)
        )
    }

    private func snapshot(
        _ occurrence: OccurrenceDefinition,
        habit: HabitDefinitionRecord,
        _ result: BehaviorSurfaceResultState
    ) -> BehaviorOccurrenceSurfaceSnapshot {
        BehaviorOccurrenceSurfaceSnapshot(
            occurrenceID: occurrence.id, behaviorID: habit.id, scheduleTemplateID: occurrence.scheduleTemplateID,
            canonicalOccurrenceKey: occurrence.occurrenceKey, domain: .habit, scheduledAt: occurrence.scheduledAt,
            timezoneID: "UTC", result: result
        )
    }

    private func noon(daysAgo: Int) -> Date {
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: Date()))!
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
    }
}
