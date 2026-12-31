import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Track applies the same day-off and amount rules as the habit screens.
final class HabitTrackRulesTests: XCTestCase {
    func testTrackGradesLeaveOutADayOffPickedInAnotherTimeZone() {
        let habitID = UUID()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        func day(_ number: Int, _ zone: String = "America/Los_Angeles") -> PlanningDay {
            PlanningDay(year: 2026, month: 8, day: number, timeZoneIdentifier: zone)
        }
        let policy = HabitResiliencePolicy(habitID: habitID, offDays: [day(4, "Asia/Kolkata")])
        XCTAssertTrue(policy.isIntentionalOffDay(day(4)))
        XCTAssertFalse(policy.isIntentionalOffDay(day(5)))

        let grade = DefaultHabitGradeService().evaluate(
            habitID: habitID,
            occurrences: [
                HabitOccurrenceEvidence(habitID: habitID, day: day(3), resolution: .completed),
                HabitOccurrenceEvidence(habitID: habitID, day: day(4), resolution: .missing),
            ],
            policy: policy,
            now: calendar.date(from: DateComponents(year: 2026, month: 8, day: 5, hour: 12))!,
            calendar: calendar
        )
        XCTAssertEqual(grade.eligibleDueCount, 1)
        XCTAssertEqual(grade.completedEligibleCount, 1)
    }

    func testUndoingARecoveryKeepsAPartialAmount() async throws {
        let now = Date()
        let habit = HabitLoggingFixture.habit(target: .quantitative(value: 8, unit: "glasses"), createdAt: now)
        let recovered = HabitLoggingFixture.occurrence(of: habit, on: now, .completed, amount: 3)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [recovered])
        let applier = CanonicalHabitRecoveryMutationApplier(
            repository: HabitBoardHistoryStub(), resolveHabit: fixture.resolve, resetHabit: fixture.reset,
            resolveOccurrence: fixture.resolveOther, recomputeStreaks: fixture.recompute
        )

        try await applier.revert(HabitRecoveryReceipt(
            habitID: habit.id, day: PlanningDay(date: now), occurrenceID: recovered.id, previousState: .pending
        ))

        XCTAssertEqual(fixture.occurrences.all.first?.state, .pending)
        XCTAssertEqual(fixture.occurrences.all.first?.recordedValue, 3)
    }
}
