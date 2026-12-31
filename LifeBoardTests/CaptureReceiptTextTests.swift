import XCTest
@testable import LifeBoard

/// A capture receipt is two lines, and neither starts with a separator.
final class CaptureReceiptTextTests: XCTestCase {
    func testTheTitleAndItsFactsAreSeparateLines() {
        let text = CaptureReceiptText("Added “Call mom” · Tomorrow 3:00 PM · Reminder 3:00 PM")
        XCTAssertEqual(text.title, "Added “Call mom”")
        XCTAssertEqual(text.facts, "Tomorrow 3:00 PM · Reminder 3:00 PM")
    }

    func testInboxIsAFactSoALongTitleCannotHideIt() {
        XCTAssertEqual(CaptureReceiptText("Added “Milk” to Inbox").title, "Added “Milk”")
        XCTAssertEqual(CaptureReceiptText("Added “Milk” to Inbox").facts, "Inbox")
        XCTAssertEqual(
            CaptureReceiptText("Added “Milk” to Inbox · Reminder Tomorrow 3:00 PM").facts,
            "Inbox · Reminder Tomorrow 3:00 PM"
        )
    }

    func testATitleKeepsItsOwnSeparatorsAndQuotes() {
        let text = CaptureReceiptText("Added “Read “Dune” · part 2” · Today")
        XCTAssertEqual(text.title, "Added “Read “Dune” · part 2”")
        XCTAssertEqual(text.facts, "Today")
    }

    func testOtherReceipts() {
        XCTAssertEqual(CaptureReceiptText("Added 3 tasks · 2 today").facts, "2 today")
        XCTAssertEqual(CaptureReceiptText("Added 3 tasks to Inbox").title, "Added 3 tasks to Inbox")
        XCTAssertNil(CaptureReceiptText("Added 3 tasks to Inbox").facts)
    }

    func testTheFieldIsAsTallAsWhatWasPasted() {
        XCTAssertEqual(ComposerFieldLines.range(for: ""), 1...4)
        XCTAssertEqual(ComposerFieldLines.range(for: "Buy milk"), 1...4)
        for separator in ["\n", "\r\n", "\r", "\u{2028}", "\u{2029}"] {
            let pasted = "Buy milk" + separator + "Pay rent tomorrow"
            XCTAssertEqual(ComposerFieldLines.range(for: pasted), 2...4)
            XCTAssertEqual(CaptureSplitter.split(pasted)?.texts, ["Buy milk", "Pay rent tomorrow"])
        }
        XCTAssertEqual(ComposerFieldLines.range(for: "a\nb\nc\nd\ne"), 4...4)
    }
}
