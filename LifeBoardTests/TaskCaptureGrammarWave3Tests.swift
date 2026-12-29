import XCTest
@testable import LifeBoard

/// Days of the month, last days, short words, and words that are only words.
final class TaskCaptureGrammarWave3Tests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// 2026-06-17 10:00 UTC, a Wednesday.
    private var now: Date { date(17, 10) }

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 6) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func parse(_ raw: String) -> ParsedCapture {
        TaskCaptureParser.parse(raw, now: now, calendar: calendar)
    }

    func testNthWeekdayOfTheMonth() {
        for text in ["Board call every 3rd Friday", "Board call every third friday of the month", "Board call 3rd friday of every month"] {
            let parsed = parse(text)
            XCTAssertEqual(parsed.repeatPattern, .monthly(.onWeekday(weekOfMonth: 3, dayOfWeek: 6)), text)
            XCTAssertEqual(parsed.cleanTitle, "Board call", text)
            XCTAssertNil(parsed.dueDate, text)
        }
        XCTAssertEqual(parse("Board call every last friday").repeatPattern, .monthly(.lastWeekday(dayOfWeek: 6)))
        // 19 June 2026 is the third Friday.
        XCTAssertEqual(parse("Board call every 3rd friday").firstRepeatDay(now: now, calendar: calendar), date(19, 10))
    }

    func testNthWeekdaySeriesFindsItsDays() {
        let days = PlannedSeriesDates.dates(
            .monthly(.onWeekday(weekOfMonth: 3, dayOfWeek: 6)),
            after: date(19), through: date(30, month: 9), calendar: calendar
        )
        XCTAssertEqual(days, [date(17, month: 7), date(21, month: 8), date(18, month: 9)])
        let last = PlannedSeriesDates.dates(
            .monthly(.lastWeekday(dayOfWeek: 6)), after: date(26), through: date(31, month: 8), calendar: calendar
        )
        XCTAssertEqual(last, [date(31, month: 7), date(28, month: 8)])
    }

    /// The saved rule has no "last weekday", so the composer says so.
    func testLastWeekdayOfTheMonthIsNotSet() {
        for text in ["Send expenses last weekday of the month", "Send expenses every last weekday"] {
            assertRepeatNotSet(text)
        }
    }

    func testDailyRulesStopOnTheirLastDay() throws {
        let parsed = parse("Stretch every day until friday")
        XCTAssertEqual(parsed.repeatPattern, .custom(.init(intervalDays: 1, endDate: date(19))))
        XCTAssertEqual(parsed.cleanTitle, "Stretch")
        XCTAssertNil(parsed.dueDate)
        let days = PlannedSeriesDates.dates(
            try XCTUnwrap(parsed.repeatPattern), after: date(17), through: date(30), calendar: calendar
        )
        XCTAssertEqual(days, [date(18), date(19)])

        let months = parse("Take tablets every 3 days ending in 6 months")
        XCTAssertEqual(months.repeatPattern, .custom(.init(intervalDays: 3, endDate: date(17, month: 12))))
        XCTAssertEqual(months.cleanTitle, "Take tablets")
    }

    func testUntilACalendarDate() {
        guard case .custom(let rule)? = parse("Stretch daily until Aug 3").repeatPattern, let end = rule.endDate else {
            return XCTFail("Expected a last day")
        }
        let parts = calendar.dateComponents([.month, .day], from: end)
        XCTAssertEqual(parts.month, 8)
        XCTAssertEqual(parts.day, 3)
    }

    /// Weekly and monthly rules cannot store an end. The repeat is set, the end
    /// stays in the title, and a chip says it is not set.
    func testAnEndTheRuleCannotKeepIsSaid() {
        let cases: [(text: String, pattern: TaskRepeatPattern)] = [
            ("Standup every monday until friday", .weekly(.monday)),
            ("Standup every weekday until friday", .weekdays),
            ("Standup every other week until friday", .biweekly(.wednesday)),
            ("Standup every month until friday", .monthly(.onDate(17)))
        ]
        for item in cases {
            let parsed = parse(item.text)
            XCTAssertEqual(parsed.repeatPattern, item.pattern, item.text)
            XCTAssertNil(parsed.dueDate, item.text)
            XCTAssertEqual(parsed.cleanTitle, "Standup until friday", item.text)
            XCTAssertEqual(CaptureGap.gaps(in: item.text, parsed: parsed), [.repeatEnd], item.text)
        }
        let kept = "Stretch every day until friday"
        XCTAssertEqual(CaptureGap.gaps(in: kept, parsed: parse(kept)), [])
    }

    /// "Daily" can stop on a day, so picking it uses the one that was typed.
    func testPickingARuleWithAnEndUsesIt() {
        let text = "Standup every monday until friday"
        var edits = CaptureEdits()
        edits.overrides.set(.repeats(.monthly), in: text, now: now, calendar: calendar)
        let monthly = edits.overrides.applied(to: parse(text), now: now, calendar: calendar)
        XCTAssertEqual(CaptureGap.gaps(in: text, parsed: monthly, edits: edits), [.repeatEnd])

        edits.overrides.set(.repeats(.daily), in: text, now: now, calendar: calendar)
        let daily = edits.overrides.applied(to: parse(text), now: now, calendar: calendar)
        XCTAssertEqual(daily.repeatPattern, .custom(.init(intervalDays: 1, endDate: date(19))))
        XCTAssertEqual(CaptureGap.gaps(in: text, parsed: daily, edits: edits), [])
    }

    func testATimeIsNotALastDay() {
        XCTAssertEqual(parse("Keep shop open daily until 5pm").repeatPattern, .daily)
        XCTAssertNil(parse("Keep shop open every day until 5pm").unkeptRepeatEnd)
    }

    func testShortWords() {
        XCTAssertEqual(parse("Gym tod").dueDate, date(17))
        XCTAssertEqual(parse("Gym tom").dueDate, date(18))
        XCTAssertEqual(parse("Gym tom #health").dueDate, date(18))
        XCTAssertEqual(parse("Gym tom 2p").dueDate, date(18, 14))
        XCTAssertEqual(parse("Gym tom 3-4pm").dueDate, date(18, 15))
        XCTAssertEqual(parse("Gym 2p").dueDate, date(17, 14))
        XCTAssertEqual(parse("Gym 2p").cleanTitle, "Gym")
        XCTAssertNil(parse("Tidy desk p2").dueDate)
    }

    func testTomStaysAName() {
        for text in ["Email Tom the report", "Lunch with Tom and Sam", "Buy Tom's present", "Review book by Tom"] {
            let parsed = parse(text)
            XCTAssertNil(parsed.dueDate, text)
            XCTAssertNil(parsed.deadline, text)
            XCTAssertEqual(parsed.cleanTitle, text)
        }
    }

    /// A capital makes it a name, except where every text has one.
    func testCapitalisedTomIsAName() {
        for text in ["Call Tom", "Call Tod", "Tom call bank", "Tod call bank", "Tom", "tom call bank"] {
            XCTAssertNil(parse(text).dueDate, text)
            XCTAssertEqual(parse(text).cleanTitle, text)
        }
        let timed = parse("Call Tom 3pm")
        XCTAssertEqual(timed.dueDate, date(17, 15), "Today at 3, with Tom")
        XCTAssertEqual(timed.cleanTitle, "Call Tom")

        XCTAssertEqual(parse("call tom").dueDate, date(18))
        XCTAssertEqual(parse("Call Tom tom").dueDate, date(18))
        XCTAssertEqual(parse("Call Tom tom").cleanTitle, "Call Tom")
        XCTAssertEqual(parse("tom 3pm call bank").dueDate, date(18, 15))
        XCTAssertEqual(parse("Tom 3pm call bank").dueDate, date(18, 15))
        XCTAssertEqual(parse("Tod 3pm call bank").dueDate, date(17, 15))
        XCTAssertEqual(parse("Tom 3pm call bank").cleanTitle, "call bank")
    }

    func testQuotedWordsStayWords() {
        for text in [
            "Read \"The Friday Book\"", "Watch “Tomorrow Never Dies”", "Frame \"every monday\"", "Print \"due friday #1 remind me\" sign"
        ] {
            let parsed = parse(text)
            XCTAssertFalse(parsed.hasProposals, text)
            XCTAssertEqual(parsed.cleanTitle, text)
            XCTAssertEqual(CaptureGap.gaps(in: text, parsed: parsed), [], text)
        }
        let dated = parse("Read \"The Friday Book\" tomorrow")
        XCTAssertEqual(dated.dueDate, date(18))
        XCTAssertEqual(dated.cleanTitle, "Read \"The Friday Book\"")
    }

    func testRemindSamIsNotAReminder() {
        let parsed = parse("Remind Sam tomorrow")
        XCTAssertNil(parsed.wantsReminder)
        XCTAssertEqual(parsed.cleanTitle, "Remind Sam")
        XCTAssertEqual(CaptureGap.gaps(in: "Remind Sam tomorrow", parsed: parsed), [])
    }

    private func assertRepeatNotSet(_ text: String, line: UInt = #line) {
        let parsed = parse(text)
        XCTAssertNil(parsed.repeatPattern, text, line: line)
        XCTAssertNil(parsed.dueDate, text, line: line)
        XCTAssertEqual(parsed.cleanTitle, text, line: line)
        XCTAssertEqual(CaptureGap.gaps(in: text, parsed: parsed), [.repeatPattern], text, line: line)
    }
}
