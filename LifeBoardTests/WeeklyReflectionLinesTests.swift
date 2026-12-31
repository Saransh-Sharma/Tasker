import LifeBoardDomain
import XCTest
@testable import LifeBoard

final class WeeklyReflectionLinesTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata") ?? .current
        return calendar
    }

    private func time(_ day: Int, _ hour: Int = 9) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)))
    }

    /// Three moods on two days are two days, each showing what was recorded
    /// last on it. The line itself names no feeling.
    func testMoodLineCitesItsDays() throws {
        let evening = WeeklyRecords.Mood(id: UUID(), day: try time(21, 20), mood: .tired)
        let next = WeeklyRecords.Mood(id: UUID(), day: try time(23), mood: .calm)
        let week = WeeklyRecords(moods: [
            next, evening, .init(id: UUID(), day: try time(21), mood: .happy)
        ])
        let line = try XCTUnwrap(WeeklyReflectionLines.lines(for: week, calendar: calendar).first)
        XCTAssertEqual(line.kind, .mood)
        XCTAssertEqual(line.fact, "2 days")
        XCTAssertEqual(line.records.map(\.id), [evening.id, next.id])
        XCTAssertEqual(line.records.map(\.detail), ["Tired", "Calm"])
        for mood in JournalMood.allCases {
            XCTAssertFalse("\(line.kind.title) \(line.fact)".localizedCaseInsensitiveContains(mood.displayName))
        }
    }

    func testEveryLineHasItsRecords() throws {
        XCTAssertTrue(WeeklyReflectionLines.lines(for: WeeklyRecords(), calendar: calendar).isEmpty)

        let taskID = UUID()
        let week = WeeklyRecords(
            finished: [.init(taskID: taskID, title: "Pay rent", at: try time(22))],
            habits: [
                .init(id: UUID(), title: "Run", daysDone: 3),
                .init(id: UUID(), title: "Read", daysDone: 0)
            ],
            focus: [
                .init(id: UUID(), at: try time(22), duration: 90 * 60),
                .init(id: UUID(), at: try time(23), duration: 30 * 60),
                .init(id: UUID(), at: try time(23), duration: 20)
            ],
            moods: [.init(id: UUID(), day: try time(22), mood: .none)]
        )
        let lines = WeeklyReflectionLines.lines(for: week, calendar: calendar)
        XCTAssertEqual(lines.map(\.kind), [.finished, .habits, .focus, .mood])
        XCTAssertEqual(lines.map(\.records.count), [1, 1, 2, 1])
        XCTAssertEqual(lines[0].fact, "1")
        XCTAssertEqual(lines[0].records.first?.taskID, taskID)
        XCTAssertEqual(lines[1].records.first?.detail, "3 days")
        XCTAssertEqual(lines[3].fact, "1 day")
    }

    func testTheDoorSaysWhatTheWeekHolds() throws {
        let at = try time(22)
        let week = WeeklyRecords(
            finished: (0..<14).map { .init(taskID: UUID(), title: "Task \($0)", at: at) },
            habits: (0..<5).map { .init(id: UUID(), title: "Habit \($0)", daysDone: 2) }
        )
        XCTAssertEqual(WeeklyReflectionLines.summary(for: week), "14 tasks done · 5 habits")
        XCTAssertNil(WeeklyReflectionLines.summary(for: WeeklyRecords()))
    }
}
