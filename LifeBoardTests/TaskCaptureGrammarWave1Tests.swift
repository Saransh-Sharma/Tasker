import XCTest
@testable import LifeBoard

/// What counts as a repeat when it is typed.
final class TaskCaptureGrammarWave1Tests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// 2026-06-17 10:00 UTC, a Wednesday.
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: 17, hour: 10))!
    }

    private func parse(_ raw: String) -> ParsedCapture {
        TaskCaptureParser.parse(raw, now: now, calendar: calendar)
    }

    func testEveryWeekIsWeekly() {
        XCTAssertEqual(parse("Water plants every week").repeatPattern, .weekly(.wednesday))
        XCTAssertEqual(parse("Water plants weekly").repeatPattern, .weekly(.wednesday))
        XCTAssertEqual(parse("Water plants every week friday").repeatPattern, .weekly(.friday))
        XCTAssertEqual(parse("Water plants every week").cleanTitle, "Water plants")
    }

    func testEveryDayIsDaily() {
        XCTAssertEqual(parse("Stretch every day").repeatPattern, .daily)
        XCTAssertEqual(parse("Stretch daily").repeatPattern, .daily)
        let timed = parse("Vitamins daily at 9am #health")
        XCTAssertEqual(timed.repeatPattern, .daily)
        XCTAssertEqual(timed.cleanTitle, "Vitamins")
    }

    func testMonthlyReportIsNotARepeat() {
        for text in ["Create monthly report", "weekly review notes", "Fix daily standup agenda", "Plan bi-weekly", "weekly review friday"] {
            XCTAssertNil(parse(text).repeatPattern, text)
        }
        XCTAssertEqual(parse("weekly review notes").cleanTitle, "weekly review notes")
    }

    /// 9:00 has passed today, and tomorrow is a Thursday.
    func testATimedWeekdayRepeatStartsOnThatWeekday() {
        let parsed = parse("Standup every monday 9am")
        XCTAssertEqual(parsed.repeatPattern, .weekly(.monday))
        XCTAssertEqual(parsed.dueDate, calendar.date(from: DateComponents(year: 2026, month: 6, day: 22, hour: 9)))
    }
}
