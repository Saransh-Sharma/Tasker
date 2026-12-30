import LifeBoardContracts
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// A briefing as it is heard.
final class SpokenTextTests: XCTestCase {
    private let calendar = BriefingFixture.calendar

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 30) -> Date { BriefingFixture.at(hour, minute, day: day) }

    private func voice(
        language: String = "en", uses24HourClock: Bool = false, saysNames: Bool = true, today: Date? = nil
    ) -> SpokenText {
        SpokenText(
            calendar: calendar, locale: Locale(identifier: "en_US"), timeZone: .gmt, language: language,
            uses24HourClock: uses24HourClock, saysNames: saysNames, today: today
        )
    }

    private func briefing(_ contents: BriefingContent...) -> Briefing {
        Briefing(
            kind: .morning, date: at(8),
            lines: contents.map { BriefingLine($0, opens: nil, calendar: calendar) }, calendar: calendar
        )
    }

    private func said(_ briefing: Briefing, _ voice: SpokenText? = nil) -> [String] {
        (voice ?? self.voice()).sentences(for: briefing).map(\.text)
    }

    /// An app-made fact, in words.
    private func words(_ fact: String, uses24Hour: Bool = false) -> String {
        SpokenWords.text(fact, clock: SpokenClock(uses24Hour: uses24Hour, calendar: calendar))
    }

    private func first(_ title: String, at start: Date? = nil) -> BriefingContent {
        .first(BriefingFixture.item(.task, title, at: start))
    }

    /// Each title, read out as the day's first task.
    private func expect(_ titles: [String: String], file: StaticString = #filePath, line: UInt = #line) {
        for (title, spoken) in titles {
            XCTAssertEqual(said(briefing(first(title))), ["First, \(spoken)."], title, file: file, line: line)
        }
    }

    // MARK: Whole briefings

    func testTheMorningEndToEnd() {
        let sentences = voice().sentences(for: BriefingBuilder.morning(BriefingFixture.morning, calendar: calendar))
        XCTAssertEqual(
            sentences.map(\.text).joined(separator: " "),
            "Tuesday. Four planned, five hours twenty. First, Write proposal at nine. "
                + "Then Design review at ten thirty. Three habits today. "
                + "Read is on twelve days. Two from earlier."
        )
        // Each sentence lights up its own line.
        XCTAssertEqual(sentences.map(\.lineIndex), [0, 0, 1, 2, 3, 3, 4])
        XCTAssertFalse(sentences.contains(where: \.needsSystemVoice))
    }

    func testTheOtherBriefings() {
        XCTAssertEqual(said(BriefingBuilder.night(BriefingFixture.night, calendar: calendar)), [
            "Five done, two left.", "One hour forty of focus.", "Two of three habits.", "Two moved to tomorrow.",
            "Tomorrow starts at nine."
        ])
        XCTAssertEqual(said(BriefingBuilder.now(BriefingFixture.now, calendar: calendar)), [
            "Now, Draft update, twenty five minutes.", "Next, Dentist at three, in forty minutes.",
            "Free until two fifty."
        ])
        XCTAssertEqual(said(BriefingBuilder.week(BriefingFixture.week, calendar: calendar)), [
            "Fourteen done, six open.", "Nine hours twenty of focus.", "Read five of seven, Walk two of three.",
            "Four moved to next week."
        ])
        XCTAssertEqual(said(BriefingBuilder.catchUp(BriefingFixture.catchUp, calendar: calendar)), [
            "Away five days.", "Four from earlier, the oldest nine days.",
            "Read, two days in a row reconnects fourteen.", "Today, two planned."
        ])
    }

    func testNothingToSayIsNotSaid() {
        XCTAssertEqual(voice().sentences(for: briefing(.nothingPlanned)), [])
    }

    // MARK: Numbers and durations

    func testNumbersAsWords() {
        let expected = [
            0: "zero", 7: "seven", 13: "thirteen", 20: "twenty", 42: "forty two", 100: "one hundred",
            305: "three hundred five", 999: "nine hundred ninety nine", 1_250: "one thousand two hundred fifty"
        ]
        for (value, spoken) in expected { XCTAssertEqual(SpokenWords.number(value), spoken) }
        XCTAssertEqual(words("5 done, 2 left"), "Five done, two left")
        XCTAssertEqual(words("12-day streak"), "Twelve day streak")
        XCTAssertEqual(words("1,250 open"), "One thousand two hundred fifty open")
    }

    func testDurations() {
        XCTAssertEqual(words("5h 20m"), "Five hours twenty")
        XCTAssertEqual(words("5 hr, 20 min"), "Five hours twenty")
        XCTAssertEqual(words("1h"), "One hour")
        XCTAssertEqual(words("40 min"), "Forty minutes")
        XCTAssertEqual(words("45m"), "Forty five minutes")
        XCTAssertEqual(words("1 min"), "One minute")
        XCTAssertEqual(words("1.5h"), "One and a half hours")
        XCTAssertEqual(words("2.25h"), "Two point two five hours")
    }

    // MARK: Times

    func testClockTimes() {
        XCTAssertEqual(words("at 9:00 AM"), "At nine")
        XCTAssertEqual(words("at 9:00\u{202F}AM"), "At nine")
        XCTAssertEqual(words("at 9:05 AM"), "At nine oh five")
        XCTAssertEqual(words("at 12:00 PM"), "At noon")
        XCTAssertEqual(words("at 12:00 AM"), "At midnight")
        XCTAssertEqual(words("at 2:20 PM"), "At two twenty")
    }

    func testA24HourClock() {
        XCTAssertEqual(words("at 14:20", uses24Hour: true), "At fourteen twenty")
        XCTAssertEqual(words("at 14:00", uses24Hour: true), "At fourteen hundred")
        XCTAssertEqual(words("at 9:05", uses24Hour: true), "At nine oh five")
        XCTAssertEqual(said(briefing(first("Run", at: at(15))), voice(uses24HourClock: true)), ["First, Run at fifteen hundred."])
    }

    /// The part of the day is said only where two times would sound alike.
    func testOnlyAnAmbiguousTimeSaysWhichPartOfTheDay() {
        let run = first("Run", at: at(9))
        XCTAssertEqual(said(briefing(run, .then(BriefingFixture.item(.event, "Film", at: at(21))))), [
            "First, Run at nine in the morning.", "Then Film at nine in the evening."
        ])
        XCTAssertEqual(said(briefing(first("Run", at: at(2)), .freeUntil(at(14)))), [
            "First, Run at two in the morning.", "Free until two in the afternoon."
        ])
        // The same time twice is not two times.
        XCTAssertEqual(said(briefing(run, .freeUntil(at(9)))), ["First, Run at nine.", "Free until nine."])
        XCTAssertEqual(
            said(briefing(run, .freeUntil(at(21))), voice(uses24HourClock: true)),
            ["First, Run at nine.", "Free until twenty one hundred."]
        )
    }

    // MARK: Days

    func testDays() {
        let friday = calendar.date(byAdding: .day, value: 3, to: at(8)) ?? at(8)
        XCTAssertEqual(SpokenWords.day(friday, today: at(8), calendar: calendar), "Friday")
        XCTAssertEqual(SpokenWords.day(friday, today: at(8, day: 20), calendar: calendar), "Friday the second")
        XCTAssertEqual(said(briefing(.day(friday, facts: [])), voice(today: at(8, day: 20))), ["Friday the second."])
    }

    /// The day is the person's, not the phone's.
    func testTheTimeZoneIsTheOneGiven() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let tokyo = SpokenText(
            calendar: calendar, locale: Locale(identifier: "en_US"), timeZone: zone, language: "en", uses24HourClock: false
        )
        XCTAssertEqual(said(briefing(.day(at(20), facts: []), first("Run", at: at(20))), tokyo), ["Wednesday.", "First, Run at five."])
    }

    func testTheClockSettingComesFromTheLocale() {
        func uses24(_ locale: String) -> Bool {
            SpokenText(calendar: calendar, locale: Locale(identifier: locale), timeZone: .gmt, language: "en").uses24HourClock
        }
        XCTAssertFalse(uses24("en_US"))
        XCTAssertTrue(uses24("de_DE"))
    }

    // MARK: Titles

    func testDotsAndLineBreaksArePauses() {
        XCTAssertEqual(words("2 planned · 5h 20m\nfirst at 9:00 AM"), "Two planned. Five hours twenty. First at nine")
        expect(["Call Mum · then Dad\nand Jo": "Call Mum, then Dad, and Jo"])
    }

    func testTitlesLoseWhatCannotBeSaid() {
        expect([
            "🎉 Plan party 🎂": "Plan party",
            "Love ❤️ list 3️⃣": "Love list",
            "**Write** _the_ `intro`": "Write the intro",
            "- [ ] Buy milk": "Buy milk",
            "[Read this](https://example.com/a)": "Read this",
            "Read: https://example.com/a?b=c": "Read",
            "Pay (www.example.com) today": "Pay today"
        ])
    }

    func testATitleIsOtherwiseSpokenAsWritten() {
        expect(["iPhone backup": "iPhone backup", "Café with Zoë": "Café with Zoë", "snake_case_name": "snake_case_name"])
        XCTAssertEqual(said(briefing(first("Why now?"))), ["First, Why now?"])
    }

    // MARK: Written forms the voice misreads

    func testClockTimesInTitles() {
        expect([
            "Call at 3:00 PM": "Call at three", "Gym 3pm": "Gym three", "Train 15:00": "Train three",
            "Shift 3-5pm": "Shift three to five"
        ])
        XCTAssertEqual(said(briefing(first("Train 15:00")), voice(uses24HourClock: true)), ["First, Train fifteen hundred."])
    }

    func testDurationsInTitles() {
        expect([
            "Drive 5h 20m": "Drive five hours twenty", "Swim 45m": "Swim forty five minutes",
            "Run 1.5h": "Run one and a half hours", "Walk 1h30": "Walk one hour thirty"
        ])
    }

    func testAmpersandPercentPlusSlashAndHash() {
        expect([
            "Mum & Dad": "Mum and Dad", "R&D plan": "R and D plan", "Get 20% off": "Get twenty percent off",
            "Mum + Dad": "Mum plus Dad", "Tea and/or cake": "Tea and or cake", "Lunch w/ Sam": "Lunch with Sam",
            "Order #12": "Order number twelve", "Sort #home": "Sort home"
        ])
    }

    func testMoneyInTitles() {
        expect([
            "Pay $20": "Pay twenty dollars", "Pay $1,200.50 rent": "Pay one thousand two hundred dollars fifty rent",
            "Return 20 €": "Return twenty euros", "Tip £1": "Tip one pound", "Raise $5k": "Raise five thousand dollars"
        ])
    }

    func testDigitsBesideLettersInTitles() {
        expect([
            "Q3 budget": "Q three budget", "Ship v2": "Ship v two", "Ship v2.1": "Ship v two point one",
            "2nd draft": "second draft", "COVID-19 test": "COVID nineteen test"
        ])
    }

    func testOtherDigitsInTitles() {
        expect([
            "Budget 2026": "Budget twenty twenty six", "Bond 007": "Bond zero zero seven", "Run 2.5 km": "Run two point five km",
            "Call 5551234": "Call five five five one two three four"
        ])
    }

    /// Whatever the title, no digit or sign reaches the bundled voice.
    func testNoDigitOrSignIsLeft() {
        let titles = [
            "24/7 & 50% + $3.99 #1", "10:30:15", "2025-12-30", "3x5", "A1/B2", "$", "5'10", "9:00–10:30", "+44 20 7946 0958",
            "99.9%", "1,2,3", "12:75", "45M", "£2.5m", "100000000000"
        ]
        let banned = CharacterSet.decimalDigits.union(CharacterSet(charactersIn: "&%+/#$€£¥₹"))
        for title in titles {
            let text = said(briefing(first(title))).joined()
            XCTAssertNil(text.rangeOfCharacter(from: banned), "\(title): \(text)")
        }
    }

    // MARK: Names off

    func testNamesOffSaysTheKindAndTheTime() {
        let quiet = voice(saysNames: false)
        XCTAssertEqual(said(BriefingBuilder.morning(BriefingFixture.morning, calendar: calendar), quiet), [
            "Tuesday.", "Four planned, five hours twenty.", "First task at nine.", "One event at ten thirty.",
            "Three habits today.", "One habit is on twelve days.", "Two from earlier."
        ])
        let titles = ["Write proposal", "Design review", "Draft update", "Dentist", "Read", "Walk"]
        for briefing in BriefingFixture.all {
            for language in ["en", "de"] {
                let text = said(briefing, voice(language: language, saysNames: false)).joined(separator: " ")
                for title in titles { XCTAssertFalse(text.contains(title), text) }
            }
        }
    }

    // MARK: Which voice

    func testAnotherScriptGoesToTheSystemVoice() {
        let sentences = voice().sentences(for: briefing(first("Позвонить маме"), .fromEarlier(2), first("Café Zoë")))
        XCTAssertEqual(sentences.map(\.needsSystemVoice), [true, false, false])
        XCTAssertEqual(sentences.first?.text, "First, Позвонить маме.")
    }

    /// A title that is only emoji says its kind, in the system's voice.
    func testAnEmojiOnlyTitleGoesToTheSystemVoice() {
        let sentences = voice().sentences(for: briefing(first("🎉", at: at(9)), .fromEarlier(2)))
        XCTAssertEqual(sentences.map(\.text), ["First task at nine.", "Two from earlier."])
        XCTAssertEqual(sentences.map(\.needsSystemVoice), [true, false])
    }

    /// The bundled voice is English only, so another language is read as the
    /// card writes it.
    func testAnotherLanguageGoesToTheSystemVoice() {
        let sentences = voice(language: "de-DE").sentences(for: BriefingBuilder.week(BriefingFixture.week, calendar: calendar))
        XCTAssertTrue(sentences.allSatisfy(\.needsSystemVoice))
        XCTAssertEqual(sentences.map(\.lineIndex), [0, 1, 2, 3])
        XCTAssertEqual(sentences.first?.text, "14 done, 6 open.")
        XCTAssertFalse(voice(language: "en-GB").sentences(for: briefing(.fromEarlier(2))).contains(where: \.needsSystemVoice))
    }
}
