import XCTest
@testable import LifeBoard

/// "Every N days" counts from the day the scheduler counts from.
final class HabitIntervalAnchorTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    func testEveryThreeDaysFollowsItsAnchor() {
        // All three phases, so no fixed epoch can agree with every one.
        for anchorDay in 1...3 {
            let due = Set(stride(from: anchorDay, through: 12, by: 3))

            let cells = HabitBoardPresentationBuilder.buildCells(
                marks: [],
                cadence: .interval(days: 3),
                referenceDate: day(12),
                dayCount: 12,
                scheduleAnchor: day(anchorDay, hour: 18),
                calendar: calendar
            )
            let drawnDue = cells.filter { $0.state == .missed || $0.state == .todayPending }
            XCTAssertEqual(Set(drawnDue.map { dayNumber($0.date) }), due, "Board, anchored on the \(anchorDay)")

            let weeks = HabitDetailCalendarBuilder.buildWeeks(
                row: row(anchor: day(anchorDay, hour: 18)), marks: [], referenceDate: day(12), dayCount: 12, calendar: calendar
            )
            let empty = weeks.flatMap(\.cells).filter { $0.state == .empty && $0.date >= day(1) }
            XCTAssertEqual(Set(empty.map { dayNumber($0.date) }), due, "Detail, anchored on the \(anchorDay)")
        }
    }

    func testDaysBeforeTheAnchorKeepTheSameRhythm() {
        let due = (1...9).filter {
            HabitBoardPresentationBuilder.shouldOccur(on: day($0), cadence: .interval(days: 3), anchor: day(8), calendar: calendar)
        }
        XCTAssertEqual(due, [2, 5, 8])
    }

    /// Home's rows are built by other code than the board; both must agree.
    func testHomeRowAndBoardAgree() async throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        for daysAgo in 0...2 {
            let anchor = try XCTUnwrap(calendar.date(byAdding: .day, value: -daysAgo, to: today))
            let board = HabitBoardPresentationBuilder.buildCells(
                marks: [], cadence: .interval(days: 3), referenceDate: today, dayCount: 7, scheduleAnchor: anchor
            )

            let summary = HabitOccurrenceSummary(
                habitID: UUID(), occurrenceID: nil, title: "Water the plants", kind: .positive, trackingMode: .dailyCheckIn,
                lifeAreaID: UUID(), lifeAreaName: "Home", cadence: .interval(days: 3), scheduleAnchor: anchor
            )
            let useCase = BuildHabitHomeProjectionUseCase(
                getDueHabitsForDateUseCase: GetDueHabitsForDateUseCase(readRepository: HabitBoardHistoryStub(agenda: [summary]))
            )
            let due: [HomeHabitRow] = try await withCheckedThrowingContinuation { continuation in
                useCase.execute(date: today) { continuation.resume(with: $0) }
            }
            XCTAssertEqual(due.first?.boardCellsCompact, board, "Due row, anchored \(daysAgo) days ago")
            XCTAssertEqual(due.first?.scheduleAnchor, anchor)

            let quiet = HomeViewModel.trackingHomeRows(from: [row(anchor: anchor, trackingMode: .lapseOnly)], on: today)
            XCTAssertEqual(quiet.first?.boardCellsCompact, board, "Quit row, anchored \(daysAgo) days ago")
        }
    }

    /// A refresh that brings no days keeps the old ones and the new schedule.
    func testEditorKeepsTheAnchor() {
        let marks = [HabitDayMark(date: day(4), state: .success)]
        let shown = row(anchor: day(1), last14Days: marks)

        let kept = row(anchor: day(2)).keepingHistory(of: shown)
        XCTAssertEqual(kept.last14Days, marks)
        XCTAssertEqual(kept.scheduleAnchor, day(2))

        let fresh = row(anchor: day(2), last14Days: [HabitDayMark(date: day(5), state: .skipped)])
        XCTAssertEqual(fresh.keepingHistory(of: shown), fresh)
    }

    private func row(
        anchor: Date?,
        trackingMode: HabitTrackingMode = .dailyCheckIn,
        last14Days: [HabitDayMark] = []
    ) -> HabitLibraryRow {
        HabitLibraryRow(
            habitID: UUID(), title: "Water the plants", kind: .positive, trackingMode: trackingMode,
            cadence: .interval(days: 3), lifeAreaID: UUID(), lifeAreaName: "Home", isPaused: false, isArchived: false,
            currentStreak: 0, bestStreak: 0, last14Days: last14Days, scheduleAnchor: anchor
        )
    }

    private func day(_ number: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 8, day: number, hour: hour))!
    }

    private func dayNumber(_ date: Date) -> Int { calendar.component(.day, from: date) }
}
