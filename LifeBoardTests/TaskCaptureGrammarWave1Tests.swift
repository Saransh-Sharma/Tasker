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

    func testEveryMonthRepeatsOnTheDayItIsPlannedFor() {
        XCTAssertEqual(parse("Water plants every month").repeatPattern, .monthly(.onDate(17)))
        XCTAssertEqual(parse("Water plants every month").cleanTitle, "Water plants")
        XCTAssertEqual(parse("Pay rent every month friday").repeatPattern, .monthly(.onDate(19)))

        let named = parse("Pay rent every month on the 5th")
        XCTAssertEqual(named.repeatPattern, .monthly(.onDate(5)))
        XCTAssertEqual(named.cleanTitle, "Pay rent")
        XCTAssertEqual(
            named.firstRepeatDay(now: now, calendar: calendar),
            calendar.date(from: DateComponents(year: 2026, month: 7, day: 5, hour: 10))
        )
    }

    func testEveryFewDays() {
        XCTAssertEqual(parse("Change filter every 3 days").repeatPattern, .custom(.init(intervalDays: 3)))
        XCTAssertEqual(parse("Stretch every other day").repeatPattern, .custom(.init(intervalDays: 2)))
        XCTAssertEqual(parse("Stretch every 1 day").repeatPattern, .daily)
    }

    func testFortnightlyNamesOneDay() {
        for text in ["Payroll every 2 weeks", "Payroll every other week"] {
            let parsed = parse(text)
            XCTAssertEqual(parsed.repeatPattern, .biweekly(.wednesday), text)
            XCTAssertEqual(parsed.cleanTitle, "Payroll", text)
            let chip = InterpretationChip.taskChips(rawText: text, parsed: parsed, now: now, calendar: calendar)
                .first { $0.systemImage == "repeat" }
            XCTAssertEqual(chip?.label, "Every 2 weeks on Wed", text)
        }
        XCTAssertEqual(parse("Payroll every other friday").repeatPattern, .biweekly(.friday))
    }

    func testFortnightlyWithADeadlineSkipsAWeek() throws {
        let current = Calendar.current
        let anchor = current.startOfDay(for: Date())
        let horizon = try XCTUnwrap(current.date(byAdding: .day, value: 45, to: anchor))
        let pattern = TaskRepeatPattern.biweekly(.init(dayOf: anchor, calendar: current))
        let days = PlannedSeriesDates.dates(pattern, after: anchor, through: horizon, calendar: current)
            .compactMap { current.dateComponents([.day], from: anchor, to: $0).day }
        XCTAssertEqual(days, [14, 28, 42])
    }

    func testEveryNamedDayIsRead() {
        for text in ["Gym every Mon and Wed", "Gym every mon, wed", "Gym every monday & wednesday"] {
            let parsed = parse(text)
            XCTAssertEqual(parsed.repeatPattern, .weekly([.monday, .wednesday]), text)
            XCTAssertEqual(parsed.cleanTitle, "Gym", text)
            XCTAssertNil(parsed.dueDate, text)
        }
        XCTAssertEqual(parse("Gym every mon, wed and fri").repeatPattern, .weekly([.monday, .wednesday, .friday]))
    }

    func testDurations() {
        XCTAssertEqual(parse("Write for 45m").duration, 45 * 60)
        XCTAssertEqual(parse("Write for 1h15m").duration, 75 * 60)
        XCTAssertEqual(parse("Write for 1h15m").cleanTitle, "Write")
    }

    func testATimeRangeIsAStartAndALength() {
        let cases: [(text: String, hour: Int, minute: Int, length: Int)] = [
            ("Standup tomorrow 3-4pm", 15, 0, 60),
            ("Standup tomorrow 9:30-10:00", 9, 30, 30),
            ("Standup tomorrow from 3 to 4:30pm", 15, 0, 90),
            ("Standup tomorrow 11-1pm", 11, 0, 120),
            ("Standup tomorrow 10pm-1am", 22, 0, 180)
        ]
        for item in cases {
            let parsed = parse(item.text)
            XCTAssertEqual(
                parsed.dueDate,
                calendar.date(from: DateComponents(year: 2026, month: 6, day: 18, hour: item.hour, minute: item.minute)),
                item.text
            )
            XCTAssertEqual(parsed.duration, TimeInterval(item.length * 60), item.text)
            XCTAssertEqual(parsed.cleanTitle, "Standup", item.text)
        }
    }

    func testBareNumbersAreNotATime() {
        for text in ["Read pages 30-45", "Order 30-40 chairs"] {
            let parsed = parse(text)
            XCTAssertNil(parsed.dueDate, text)
            XCTAssertNil(parsed.duration, text)
            XCTAssertEqual(parsed.cleanTitle, text)
        }
    }

    /// ✕ on the length keeps the start; ✕ on the time keeps the words.
    func testEachHalfOfARangeCanBeRemoved() throws {
        let text = "Standup tomorrow 3-4pm"
        let chips = InterpretationChip.taskChips(rawText: text, parsed: parse(text), now: now, calendar: calendar)

        let length = try XCTUnwrap(chips.first { $0.systemImage == "timer" })
        let noLength = try XCTUnwrap(CaptureDismissal(chip: length, in: text, now: now, calendar: calendar))
        let timed = TaskCaptureParser.parse(text, now: now, calendar: calendar, dismissing: [noLength])
        XCTAssertNil(timed.duration)
        XCTAssertEqual(timed.dueDate, parse(text).dueDate)

        let when = try XCTUnwrap(chips.first { $0.systemImage == "calendar" })
        let noTime = try XCTUnwrap(CaptureDismissal(chip: when, in: text, now: now, calendar: calendar))
        let plain = TaskCaptureParser.parse(text, now: now, calendar: calendar, dismissing: [noTime])
        XCTAssertNil(plain.dueDate)
        XCTAssertNil(plain.duration)
        XCTAssertEqual(plain.cleanTitle, text)
    }
}
