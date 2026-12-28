import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class HabitHistoryRecoveryTests: XCTestCase {
    private let habitID = UUID()
    private let templateID = UUID()
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 9))! }

    func testUndoneCheckInIsNotRestored() {
        let other = UUID()
        let keys = [
            "habit_positive_complete:\(habitID):2026-09-01",
            "habit_positive_complete:\(habitID):2026-09-02",
            "habit_positive_complete_undo:\(habitID):2026-09-02",
            "habit_positive_complete:\(habitID):2026-09-03",
            "habit_positive_complete_undo:\(habitID):2026-09-03",
            "habit_positive_complete:\(habitID):2026-09-03:cycle1",
            "habit_positive_complete:\(other):2026-09-04",
            "task_complete:\(habitID):2026-09-05",
        ]
        XCTAssertEqual(HabitHistoryRecovery.completedDays(keys: keys, habitID: habitID), ["2026-09-01", "2026-09-03"])
    }

    func testDeletedDaysComeBackAndTheRunIsWhole() {
        let kept = (0..<90).map { stored(daysAgo: $0, .completed) }
        let restored = recover(daysAgo: Array(0..<120), existing: kept)

        XCTAssertEqual(restored.count, 30)
        XCTAssertTrue(restored.allSatisfy { $0.state == .completed })
        let run = HabitRunBuilder.run(for: habit(), occurrences: restored + kept, referenceDate: now, calendar: calendar)
        XCTAssertEqual(run.current, 120)
    }

    /// A day without a completion may have been missed, paused, or done on
    /// another device, so nothing is written for it.
    func testOnlyKnownDaysAreWrittenAndGapsStillCount() {
        let kept = [stored(daysAgo: 110, .completed)]
        let restored = recover(daysAgo: [120, 119, 114, 113], existing: kept)
        XCTAssertTrue(restored.allSatisfy { $0.state == .completed })
        XCTAssertEqual(restored.map { RestoredHabitGap(stored: $0.generationWindow) },
                       [.init(), .init(), .init(before: 4), .init(after: 2)])

        let run = HabitRunBuilder.run(for: habit(), occurrences: restored + kept, referenceDate: date(daysAgo: 110), calendar: calendar)
        XCTAssertEqual(run.shownUp, 5)
        XCTAssertLessThan(run.current, 5, "Four empty days are not bridged silently")
    }

    /// The iPad has the four days the phone could not account for.
    func testAnotherDeviceFillsTheGap() {
        let phone = recover(daysAgo: [120, 119, 114, 113], existing: [])
        let tablet = recover(daysAgo: [118, 117, 116, 115], existing: phone)
        XCTAssertEqual(tablet.count, 4)
        let run = HabitRunBuilder.run(for: habit(), occurrences: phone + tablet, referenceDate: date(daysAgo: 113), calendar: calendar)
        XCTAssertEqual(run.current, 8)
        XCTAssertEqual(run.coversLeft, HabitRun.maximumCover)
    }

    func testRunningAgainAddsNothingAndStoredDaysWin() {
        let kept = [stored(daysAgo: 118, .skipped)]
        let first = recover(daysAgo: [120, 119, 118, 117], existing: kept)
        XCTAssertEqual(first.count, 3, "The stored skip is left as it is")
        XCTAssertTrue(recover(daysAgo: [120, 119, 118, 117], existing: kept + first).isEmpty)
        XCTAssertEqual(recover(daysAgo: [120, 119, 118, 117], existing: kept).map(\.id), first.map(\.id), "Two devices agree on the same records")
    }

    private func recover(daysAgo: [Int], existing: [OccurrenceDefinition]) -> [OccurrenceDefinition] {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        return HabitHistoryRecovery.occurrences(
            for: habit(),
            template: ScheduleTemplateDefinition(id: templateID, sourceType: .habit, sourceID: habitID, timezoneID: "Asia/Kolkata", windowStart: "08:00"),
            rules: [],
            completedDays: Set(daysAgo.map { formatter.string(from: date(daysAgo: $0)) }),
            existing: existing,
            now: now,
            calendar: calendar
        )
    }

    private func habit() -> HabitDefinitionRecord {
        HabitDefinitionRecord(id: habitID, lifeAreaID: UUID(), title: "Read", habitType: "check_in",
                              createdAt: date(daysAgo: 400), updatedAt: now)
    }

    private func date(daysAgo: Int) -> Date { calendar.date(byAdding: .day, value: -daysAgo, to: now)! }

    private func stored(daysAgo: Int, _ state: OccurrenceState) -> OccurrenceDefinition {
        let date = date(daysAgo: daysAgo)
        return OccurrenceDefinition(
            id: UUID(), occurrenceKey: "k\(daysAgo)", scheduleTemplateID: templateID, sourceType: .habit, sourceID: habitID,
            scheduledAt: date, state: state, isGenerated: true, createdAt: date, updatedAt: date
        )
    }
}
