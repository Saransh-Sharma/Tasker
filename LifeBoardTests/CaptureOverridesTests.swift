import XCTest
@testable import LifeBoard

/// A value picked on a chip wins over the typed one, and the text stays as typed.
@MainActor
final class CaptureOverridesTests: XCTestCase {
    private let calendar = Calendar.current
    /// A Monday.
    private var now: Date {
        calendar.date(from: DateComponents(year: 2030, month: 5, day: 20, hour: 10))!
    }

    func testDateOverrideKeepsTextAndTime() throws {
        let text = "Call mom tomorrow 3pm"
        let composer = previewing(text)

        composer.choose(.day(day(4)), now: now, calendar: calendar)

        XCTAssertEqual(composer.draftText, text)
        let parsed = try capture(of: composer)
        XCTAssertEqual(parsed.dueDate, calendar.date(bySettingHour: 15, minute: 0, second: 0, of: day(4)))
        XCTAssertFalse(parsed.isAllDay)
        XCTAssertEqual(parsed.cleanTitle, "Call mom")
    }

    func testOverrideSurvivesFurtherTyping() {
        let composer = previewing("Call mom tomorrow 3pm")
        composer.choose(.day(day(4)), now: now, calendar: calendar)

        composer.draftText = "Call mom tomorrow 3pm about the car"
        XCTAssertTrue(composer.captureEdits.overrides.contains(.when))
        composer.draftText = "Call mom about the car"
        XCTAssertTrue(composer.captureEdits.overrides.contains(.when), "The picked day replaced the words")

        let parsed = reread(composer.draftText, composer.captureEdits)
        XCTAssertEqual(parsed.dueDate.map { calendar.isDate($0, inSameDayAs: day(4)) }, true)
    }

    func testClearingAnOverrideRestoresTheParse() throws {
        let composer = previewing("Call mom tomorrow 3pm")
        let typed = try capture(of: composer)
        composer.choose(.day(day(4)), now: now, calendar: calendar)
        XCTAssertNotEqual(try capture(of: composer), typed)

        composer.clearOverride(.when, now: now, calendar: calendar)

        XCTAssertEqual(try capture(of: composer), typed)
        XCTAssertTrue(composer.captureEdits.isEmpty)
    }

    func testTypingAnotherDateWins() {
        let composer = previewing("Call mom tomorrow")
        composer.choose(.day(day(4)), now: now, calendar: calendar)
        composer.draftText = "Call mom today"
        XCTAssertFalse(composer.captureEdits.overrides.contains(.when))
    }

    func testNewTextStartsClean() {
        let composer = previewing("Call mom tomorrow")
        composer.choose(.duration(45 * 60), now: now, calendar: calendar)
        composer.draftText = ""
        XCTAssertTrue(composer.captureEdits.isEmpty)
    }

    func testTimeReminderDurationAndRepeat() throws {
        let composer = previewing("Call mom tomorrow remind me")
        composer.choose(.time(CaptureClockTime(hour: 16, minute: 30)), now: now, calendar: calendar)
        composer.choose(.reminder(.tenMinutesBefore), now: now, calendar: calendar)
        composer.choose(.duration(25 * 60), now: now, calendar: calendar)
        composer.choose(.repeats(.weekly), now: now, calendar: calendar)

        let parsed = try capture(of: composer)
        XCTAssertEqual(parsed.dueDate, calendar.date(bySettingHour: 16, minute: 30, second: 0, of: day(1)))
        XCTAssertEqual(
            parsed.reminderDate(now: now, calendar: calendar),
            calendar.date(bySettingHour: 16, minute: 20, second: 0, of: day(1))
        )
        XCTAssertEqual(parsed.duration, 25 * 60)
        XCTAssertEqual(parsed.repeatPattern, .weekly(.tuesday))
    }

    func testReminderOffLeavesAChipToTurnItOn() throws {
        let composer = previewing("Call mom tomorrow 3pm remind me")
        composer.choose(.reminder(.off), now: now, calendar: calendar)

        XCTAssertNil(try capture(of: composer).reminderDate(now: now, calendar: calendar))
        let items = ComposerChipItem.items(for: try XCTUnwrap(composer.interpretation), edits: composer.captureEdits)
        XCTAssertTrue(items.contains(.unset(.reminder)))
        XCTAssertFalse(items.contains(.gap(.reminder)))
    }

    /// "Dentist" alone would ask whether it is a task; with a picked day it is one.
    func testPickedValueKeepsPlainWordsATask() {
        var edits = CaptureEdits()
        edits.overrides.set(.day(day(4)), in: "Dentist", now: now, calendar: calendar)
        let answer = LifeThreadIntentResolution.answer(.init(prompt: "Dentist", destination: .home))
        guard case .captureDraft(let draft) = answer.honouring(edits) else { return XCTFail("Expected a task") }
        XCTAssertNotNil(draft.seed?.parsedCapture?.dueDate)
    }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!
    }

    private func reread(_ text: String, _ edits: CaptureEdits) -> ParsedCapture {
        edits.overrides.applied(
            to: TaskCaptureParser.parse(text, now: now, calendar: calendar, dismissing: edits.dismissals),
            now: now,
            calendar: calendar
        )
    }

    private func previewing(_ text: String) -> LifeThreadComposerCoordinator {
        let composer = LifeThreadComposerCoordinator()
        composer.draftText = text
        composer.showInterpretation(for: LifeThreadCaptureDraft(
            kind: .task,
            text: text,
            destination: .home,
            seed: CaptureSeed(rawText: text, parsedCapture: TaskCaptureParser.parse(text, now: now, calendar: calendar))
        ))
        return composer
    }

    private func capture(of composer: LifeThreadComposerCoordinator) throws -> ParsedCapture {
        try XCTUnwrap(composer.interpretation?.taskCapture)
    }
}
