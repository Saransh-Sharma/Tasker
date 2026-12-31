import XCTest
@testable import LifeBoard

/// "3 a week" reaches Home with the habit, so its quiet days stay quiet.
final class HabitGoalPropagationTests: XCTestCase {
    private let calendar = Calendar.current
    private let weekly = HabitTargetConfig(target: .quota(count: 3, period: .week))

    func testQuietDaysAreNotMissedOnHomeRows() async throws {
        let goalRow = try await homeRow(for: summary(target: weekly))
        XCTAssertEqual(goalRow.periodGoal, HabitPeriodGoal(weekly))
        XCTAssertFalse(goalRow.boardCellsCompact.contains { $0.state == .missed })
        XCTAssertFalse(goalRow.boardCellsExpanded.contains { $0.state == .missed })

        let dailyRow = try await homeRow(for: summary(target: nil))
        XCTAssertNil(dailyRow.periodGoal)
        XCTAssertTrue(dailyRow.boardCellsCompact.contains { $0.state == .missed })
    }

    func testHomeRowsStartWhenTheHabitDid() async throws {
        let row = try await homeRow(for: summary(target: nil, createdAt: day(2)))
        XCTAssertEqual(row.boardCellsCompact.filter { $0.state == .future }.map(\.date), [6, 5, 4].map(day))
    }

    /// Values stored before the goal travelled with them still open.
    func testOlderStoredValuesStillDecode() throws {
        let summary = summary(target: weekly, createdAt: day(2))
        let stripped = try removing(["targetConfig", "createdAt", "scheduleAnchor"], from: summary)
        let decoded = try JSONDecoder().decode(HabitOccurrenceSummary.self, from: stripped)
        XCTAssertEqual(decoded.habitID, summary.habitID)
        XCTAssertNil(decoded.targetConfig)
        XCTAssertNil(decoded.createdAt)

        let row = HabitLibraryRow(
            habitID: UUID(), title: "Run", kind: .positive, trackingMode: .dailyCheckIn, lifeAreaID: UUID(),
            lifeAreaName: "Health", isPaused: false, isArchived: false, currentStreak: 0, bestStreak: 0,
            scheduleAnchor: day(1), createdAt: day(2)
        )
        let oldRow = try JSONDecoder().decode(HabitLibraryRow.self, from: removing(["createdAt", "scheduleAnchor"], from: row))
        XCTAssertEqual(oldRow.habitID, row.habitID)
        XCTAssertNil(oldRow.createdAt)
    }

    /// Done three days ago; every other day was left alone.
    private func summary(target: HabitTargetConfig?, createdAt: Date? = nil) -> HabitOccurrenceSummary {
        HabitOccurrenceSummary(
            habitID: UUID(), occurrenceID: nil, title: "Run", kind: .positive, trackingMode: .dailyCheckIn,
            lifeAreaID: UUID(), lifeAreaName: "Health",
            last14Days: [HabitDayMark(date: day(3), state: .success)],
            createdAt: createdAt, targetConfig: target
        )
    }

    private func homeRow(for summary: HabitOccurrenceSummary) async throws -> HomeHabitRow {
        let useCase = BuildHabitHomeProjectionUseCase(
            getDueHabitsForDateUseCase: GetDueHabitsForDateUseCase(readRepository: HabitBoardHistoryStub(agenda: [summary]))
        )
        let rows: [HomeHabitRow] = try await withCheckedThrowingContinuation { continuation in
            useCase.execute(date: day(0)) { continuation.resume(with: $0) }
        }
        return try XCTUnwrap(rows.first)
    }

    private func removing(_ keys: [String], from value: some Encodable) throws -> Data {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
        for key in keys { object[key] = nil }
        return try JSONSerialization.data(withJSONObject: object)
    }

    private func day(_ daysAgo: Int) -> Date {
        calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: Date()))!
    }
}
