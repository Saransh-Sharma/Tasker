import XCTest
@testable import LifeBoard

/// A repeat or reminder that was asked for and not read is said out loud.
final class CaptureGapTests: XCTestCase {
    func testUnparsedEveryIsFlagged() {
        // "Every month", "every 3 days" and "every other week" are read now.
        for text in ["Tidy desk every 3 weeks", "Check boiler every year", "Send expenses every last weekday of the month"] {
            XCTAssertEqual(gaps(text), [.repeatPattern], text)
        }
    }

    /// An unfinished "every" says so while the rest is being typed.
    func testTrailingEveryIsFlagged() {
        for text in ["Stretch every", "Stretch every ", "Stretch every 3", "Stretch every other", "Stretch every mo"] {
            XCTAssertEqual(gaps(text), [.repeatPattern], text)
        }
        for text in ["Read every chapter", "Create monthly report", "Remind Sam", "every"] {
            XCTAssertEqual(gaps(text), [], text)
        }
    }

    func testATrailingEveryIsEnoughToShowTheChip() async {
        let resolution = await TaskCaptureIntentAdapter().resolve(.init(text: "Stretch every", destination: .home))
        guard case .captureDraft(let draft)? = resolution else { return XCTFail("Expected a task") }
        XCTAssertEqual(draft.kind, .task)
    }

    func testParsedEveryIsNotFlagged() {
        for text in ["Water plants every month", "Payroll every other week", "Water plants every day", "Standup every monday 9am", "Payroll every 2 weeks"] {
            XCTAssertEqual(gaps(text), [], text)
        }
    }

    func testOtherUsesOfTheWordsAreLeftAlone() {
        for text in ["Read every chapter", "Create monthly report", "Remind Sam about Friday", "every month"] {
            XCTAssertEqual(gaps(text), [], text)
        }
    }

    func testUnparsedReminderIsFlagged() {
        XCTAssertEqual(gaps("Call mom tomorrow remind me 10 min before"), [.reminder])
        XCTAssertEqual(gaps("Remind me to call mom tomorrow"), [])
        XCTAssertEqual(gaps("Call mom tomorrow 3pm remind me #family"), [], "A tag may follow")
    }

    func testARemovedRepeatIsNotAGap() throws {
        let text = "Standup every monday"
        let chip = InterpretationChip(label: "Weekly", systemImage: "repeat", sourceTexts: ["every monday"])
        let dismissal = try XCTUnwrap(CaptureDismissal(chip: chip, in: text))
        XCTAssertEqual(CaptureGap.gaps(in: text, parsed: TaskCaptureParser.parse(text, dismissing: [dismissal])), [])
    }

    func testPickingARepeatClosesTheGap() {
        let text = "Water plants every 3 months"
        var edits = CaptureEdits()
        edits.overrides.set(.repeats(.monthly), in: text)
        let parsed = edits.overrides.applied(to: TaskCaptureParser.parse(text))
        XCTAssertNotNil(parsed.repeatPattern)
        XCTAssertEqual(CaptureGap.gaps(in: text, parsed: parsed, edits: edits), [])
    }

    func testAGapIsEnoughToBeATask() async {
        let resolution = await TaskCaptureIntentAdapter()
            .resolve(.init(text: "Water plants every 3 months", destination: .home))
        guard case .captureDraft(let draft)? = resolution else { return XCTFail("Expected a task") }
        XCTAssertEqual(draft.kind, .task)
    }

    private func gaps(_ text: String) -> [CaptureGap] {
        CaptureGap.gaps(in: text, parsed: TaskCaptureParser.parse(text))
    }
}
