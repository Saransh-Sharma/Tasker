import XCTest
@testable import LifeBoard

final class HabitBoardWeekScoreTests: XCTestCase {

    func testGoalContributesItsCountAndDaysOffNothing() {
        let daily = makeRow([
            makeCell("2026-04-01", .done(depth: 1)),
            makeCell("2026-04-02", .bridge(kind: .single, source: .skipped)),
            makeCell("2026-04-03", .done(depth: 2)),
            makeCell("2026-04-04", .missed),
            makeCell("2026-04-05", .done(depth: 1)),
        ])
        XCTAssertEqual(score([daily]), HabitBoardWeekScore(done: 3, due: 4))

        let twoDone = makeGoalRow(done: 2)
        XCTAssertEqual(score([twoDone], goals: [twoDone.habitID: weekly(3)]), HabitBoardWeekScore(done: 2, due: 3))

        let fourDone = makeGoalRow(done: 4)
        XCTAssertEqual(score([fourDone], goals: [fourDone.habitID: weekly(3)]), HabitBoardWeekScore(done: 3, due: 3))

        let allOff = makeRow([
            makeCell("2026-04-04", .bridge(kind: .middle, source: .notScheduled)),
            makeCell("2026-04-05", .bridge(kind: .middle, source: .skipped)),
        ])
        XCTAssertEqual(score([allOff]), .nothingDue)

        XCTAssertEqual(
            score([daily, twoDone, fourDone, allOff], goals: [twoDone.habitID: weekly(3), fourDone.habitID: weekly(3)]),
            HabitBoardWeekScore(done: 8, due: 10)
        )
    }

    func testMonthlyGoalIsLeftOut() {
        let row = makeGoalRow(done: 4)
        let goal = HabitPeriodGoal(HabitTargetConfig(target: .quota(count: 12, period: .month)))!

        XCTAssertEqual(score([row], goals: [row.habitID: goal]), .nothingDue)
    }

    func testCoveredDayAndTodayAreDueButNotDone() {
        let row = makeRow([
            makeCell("2026-04-06", .done(depth: 1)),
            makeCell("2026-04-07", .bridge(kind: .single, source: .covered)),
            makeCell("2026-04-08", .todayPending, isToday: true),
        ])

        XCTAssertEqual(score([row]), HabitBoardWeekScore(done: 1, due: 3))
    }

    /// The board can page past today, where its cells look like open days.
    func testFutureDaysNeverCount() {
        let row = makeRow([
            makeCell("2026-04-07", .done(depth: 1)),
            makeCell("2026-04-08", .missed),
            makeCell("2026-04-09", .missed),
            makeCell("2026-04-10", .todayPending, isToday: true),
            makeCell("2026-04-11", .future),
        ])
        XCTAssertEqual(score([row]), HabitBoardWeekScore(done: 1, due: 2))

        let nextWeek = makeRow([makeCell("2026-04-15", .bridge(kind: .middle, source: .notScheduled))])
        XCTAssertEqual(score([nextWeek], goals: [nextWeek.habitID: weekly(3)]), .nothingDue)
    }

    func testOnlyTheLastSevenDaysCount() {
        let row = makeRow((1...8).map { makeCell("2026-04-0\($0)", .done(depth: $0)) })

        XCTAssertEqual(score([row]), HabitBoardWeekScore(done: 7, due: 7))
    }

    func testNothingDueReadsNothingDue() {
        XCTAssertEqual(HabitBoardWeekScore.nothingDue.text, "Nothing due")
        XCTAssertNil(HabitBoardWeekScore.nothingDue.percent)
        XCTAssertEqual(HabitBoardWeekScore.nothingDue.fraction, 0)

        let score = HabitBoardWeekScore(done: 3, due: 4)
        XCTAssertEqual(score.text, "3 of 4 due days")
        XCTAssertEqual(score.percent, 75)
    }

    private func score(
        _ rows: [HabitBoardRowPresentation],
        goals: [UUID: HabitPeriodGoal] = [:]
    ) -> HabitBoardWeekScore {
        HabitBoardPresentationBuilder.weekScore(
            rows: rows,
            goals: goals,
            today: Self.date("2026-04-08"),
            calendar: Self.calendar
        )
    }

    private func weekly(_ count: Int) -> HabitPeriodGoal {
        HabitPeriodGoal(HabitTargetConfig(target: .quota(count: count, period: .week)))!
    }

    /// Seven days, the first `done` of them done and the rest quiet.
    private func makeGoalRow(done: Int) -> HabitBoardRowPresentation {
        makeRow((1...7).map { day in
            makeCell("2026-04-0\(day)", day <= done ? .done(depth: day) : .bridge(kind: .middle, source: .notScheduled))
        })
    }

    private func makeRow(_ cells: [HabitBoardCell]) -> HabitBoardRowPresentation {
        HabitBoardRowPresentation(
            habitID: UUID(),
            title: "Habit",
            iconSymbolName: "circle",
            accentHex: "#4E9A2F",
            colorFamily: .green,
            currentStreak: 1,
            bestStreak: 1,
            cells: cells,
            metrics: HabitBoardPresentationBuilder.metrics(for: cells, currentStreak: 1, bestStreak: 1)
        )
    }

    private func makeCell(
        _ value: String,
        _ state: HabitBoardCellState,
        isToday: Bool = false
    ) -> HabitBoardCell {
        let day = Self.date(value)
        return HabitBoardCell(
            date: day,
            state: state,
            isToday: isToday,
            isWeekend: Self.calendar.isDateInWeekend(day)
        )
    }

    private static func date(_ value: String) -> Date {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value) ?? Date.distantPast
    }

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }
}
