import XCTest
@testable import LifeBoard

/// Logging on Home redraws the day that was logged and no other.
@MainActor
final class HabitHomePatchTests: XCTestCase {
    private let calendar = Calendar.current

    func testLoggingOnHomeKeepsQuietDaysQuiet() throws {
        let goal = try XCTUnwrap(HabitPeriodGoal(HabitTargetConfig(target: .quota(count: 3, period: .week))))
        let before = row(goal: goal, createdAt: nil, withCells: true)
        XCTAssertFalse(before.boardCellsCompact.contains { $0.state == .missed })

        let after = try XCTUnwrap(try makeViewModel().optimisticHabitRow(from: before, request: .resolve(.complete), on: Date()))

        XCTAssertEqual(after.boardCellsCompact.last?.state, .done(depth: 2))
        XCTAssertFalse(after.boardCellsCompact.contains { $0.state == .missed })
        XCTAssertFalse(after.boardCellsExpanded.contains { $0.state == .missed })
        XCTAssertEqual(after.periodGoal, goal)
    }

    func testLoggingOnHomeKeepsDaysBeforeTheHabitBlank() throws {
        let before = row(goal: nil, createdAt: day(2), withCells: true)
        let after = try XCTUnwrap(try makeViewModel().optimisticHabitRow(from: before, request: .resolve(.complete), on: Date()))

        XCTAssertEqual(after.boardCellsCompact.filter { $0.state == .future }.map(\.date), [6, 5, 4].map(day))
        XCTAssertEqual(after.createdAt, day(2))
    }

    /// Rows without drawn cells build them from the habit's own rules.
    func testRowsWithoutCellsUseTheGoalToo() throws {
        let goal = try XCTUnwrap(HabitPeriodGoal(HabitTargetConfig(target: .quota(count: 3, period: .week))))
        let bare = row(goal: goal, createdAt: nil, withCells: false)
        let after = try XCTUnwrap(try makeViewModel().optimisticHabitRow(from: bare, request: .resolve(.complete), on: Date()))
        XCTAssertFalse(after.boardCellsCompact.contains { $0.state == .missed })
    }

    /// Done three days ago, nothing since.
    private func row(goal: HabitPeriodGoal?, createdAt: Date?, withCells: Bool) -> HomeHabitRow {
        let marks = (0..<30).reversed().map { HabitDayMark(date: day($0), state: $0 == 3 ? .success : .none) }
        func cells(_ count: Int) -> [HabitBoardCell] {
            guard withCells else { return [] }
            return HabitBoardPresentationBuilder.buildCells(
                marks: marks, cadence: .daily(), referenceDate: day(0), dayCount: count, periodGoal: goal, createdAt: createdAt
            )
        }
        return HomeHabitRow(
            habitID: UUID(), title: "Run", kind: .positive, trackingMode: .dailyCheckIn, lifeAreaName: "Health",
            iconSymbolName: "figure.run", last14Days: marks, boardCellsCompact: cells(7), boardCellsExpanded: cells(30),
            periodGoal: goal, createdAt: createdAt
        )
    }

    private func makeViewModel() throws -> HomeViewModel {
        let suiteName = "HabitHomePatchTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let coordinator = V3TestHarness.makeCoordinator(
            taskDefinitionRepository: InMemoryTaskDefinitionRepositoryStub(),
            projectRepository: CalendarProjectRepositoryStub(projects: [.createInbox()])
        )
        return HomeViewModel(useCaseCoordinator: coordinator, userDefaults: defaults)
    }

    private func day(_ daysAgo: Int) -> Date {
        calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: Date()))!
    }
}
