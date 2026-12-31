import LifeBoardContracts
import XCTest
@testable import LifeBoard

/// A widget tap counts like a log in the app, for the day it was made.
final class HabitWidgetLogTests: XCTestCase {
    private let calendar = Calendar.current

    func testALateWidgetLogCompletesItsOwnDayAndRecounts() async {
        let habit = HabitLoggingFixture.habit(createdAt: noon(daysAgo: 1))
        let yesterday = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 1), .missed)
        let today = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 0), .completed)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [yesterday, today])

        let isSettled = await apply(occurrence: yesterday, behaviorID: habit.id, to: fixture)

        XCTAssertTrue(isSettled)
        XCTAssertEqual(fixture.occurrences.all.first { $0.id == yesterday.id }?.state, .completed)
        XCTAssertEqual(fixture.habits.all.first?.streakCurrent, 2)
    }

    func testATrackerLogStillResolves() async {
        let habit = HabitLoggingFixture.habit(createdAt: noon(daysAgo: 1))
        let entry = HabitLoggingFixture.occurrence(of: habit, on: noon(daysAgo: 0), .pending)
        // No such habit: the behavior is a tracker.
        let fixture = HabitLoggingFixture(habits: [], occurrences: [entry])

        let isSettled = await apply(occurrence: entry, behaviorID: UUID(), to: fixture)

        XCTAssertTrue(isSettled)
        XCTAssertEqual(fixture.occurrences.all.first?.state, .completed)
    }

    private func apply(occurrence: OccurrenceDefinition, behaviorID: UUID, to fixture: HabitLoggingFixture) async -> Bool {
        let command = BehaviorOccurrenceActionCommand(
            occurrenceID: occurrence.id, behaviorID: behaviorID, action: .complete,
            createdAt: occurrence.scheduledAt, expiresAt: occurrence.scheduledAt.addingTimeInterval(15 * 60)
        )
        return await withCheckedContinuation { continuation in
            fixture.resolve.apply(widgetCommand: command, otherBehavior: fixture.resolveOther) { continuation.resume(returning: $0) }
        }
    }

    private func noon(daysAgo: Int) -> Date {
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: Date()))!
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
    }
}
