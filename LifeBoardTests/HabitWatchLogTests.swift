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

    func testWatchAndWidgetReplayKeepOneGlassOnTheOriginalDay() async throws {
        let habit = HabitLoggingFixture.habit(target: .quantitative(value: 8, unit: "glasses"), createdAt: noon(daysAgo: 2))
        let yesterday = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 1), .missed)
        let today = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 0), .pending)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [yesterday, today])
        let scope = UUID()
        let origin = BehaviorOccurrenceOrigin(
            workspaceID: scope, occurrence: snapshot(yesterday, habit: habit, .unresolved),
            habit: .init(habitID: habit.id, title: "Water", currentAmount: 0, targetValue: 8, stepValue: 1)
        )
        let tap = BehaviorOccurrenceActionCommand(
            occurrenceID: yesterday.id, behaviorID: habit.id, action: .complete,
            createdAt: noon(daysAgo: 1), origin: origin
        )
        let payload = try tap.watchUserInfoPayload()
        let received = try XCTUnwrap(BehaviorOccurrenceActionCommand.decodeWatchUserInfo(payload))
        XCTAssertEqual(received, tap)
        XCTAssertEqual(received.origin?.workspaceID, scope)
        XCTAssertNotEqual(received.commandID, received.occurrenceID)
        try await apply(received, to: fixture)
        let settled = await withCheckedContinuation { continuation in
            fixture.resolve.apply(widgetCommand: tap, otherBehavior: fixture.resolveOther, amounts: fixture.logAmount) {
                continuation.resume(returning: $0)
            }
        }
        XCTAssertTrue(settled)
        XCTAssertEqual(fixture.occurrences.all.first { $0.id == yesterday.id }?.recordedValue, 1)
        XCTAssertNotEqual(fixture.occurrences.all.first { $0.id == yesterday.id }?.state, .completed)
        XCTAssertNil(fixture.occurrences.all.first { $0.id == today.id }?.recordedValue)
        XCTAssertEqual(fixture.occurrences.all.count, 2)
    }

    func testADeletedWatchOccurrenceCannotRecreateOrCompleteItsReplacement() async throws {
        let habit = HabitLoggingFixture.habit(createdAt: noon(daysAgo: 1))
        let removed = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 0), .pending)
        let replacement = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 0), .pending)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [replacement])
        do {
            try await apply(command(for: removed, habit: habit, madeAt: Date()), to: fixture)
            XCTFail("A stale occurrence should be unavailable")
        } catch HabitRuntimeError.occurrenceNotFound {}
        XCTAssertEqual(fixture.occurrences.all, [replacement])
    }

    func testOlderSnapshotWithoutWorkspaceStillDecodes() throws {
        let data = try JSONEncoder().encode(TaskListWidgetSnapshot())
        XCTAssertNil(try JSONDecoder().decode(TaskListWidgetSnapshot.self, from: data).behaviorWorkspaceID)
        var next = TaskListWidgetSnapshot()
        next.behaviorWorkspaceID = UUID()
        let decoded = try JSONDecoder().decode(TaskListWidgetSnapshot.self, from: JSONEncoder().encode(next))
        XCTAssertEqual(decoded.behaviorWorkspaceID, next.behaviorWorkspaceID)
    }

    private func apply(_ command: BehaviorOccurrenceActionCommand, to fixture: HabitLoggingFixture) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            fixture.resolve.execute(watchCommand: command, amounts: fixture.logAmount) { continuation.resume(with: $0) }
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
