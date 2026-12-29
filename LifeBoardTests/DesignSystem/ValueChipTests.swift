import LifeBoardUI
import XCTest

final class ValueChipTests: XCTestCase {
    func testAccessibilityLabelJoinsLabelAndValue() {
        let filled = ValueChipPresentation(label: "Deadline", state: .filled("Tomorrow 3:00 PM"))
        XCTAssertEqual(filled.accessibilityLabel, "Deadline, Tomorrow 3:00 PM")
        XCTAssertEqual(filled.visibleText, "Tomorrow 3:00 PM")
    }

    func testEmptyChipNamesOnlyItsLabelAndCannotClear() {
        let empty = ValueChipPresentation(label: "Deadline", state: .empty)
        XCTAssertEqual(empty.accessibilityLabel, "Deadline")
        XCTAssertEqual(empty.visibleText, "Deadline")
        XCTAssertFalse(empty.allowsClearing)
    }

    func testAttentionDoesNotRepeatTheLabel() {
        let attention = ValueChipPresentation(label: "Repeat", state: .attention("Repeat not set"))
        XCTAssertEqual(attention.accessibilityLabel, "Repeat not set")
        XCTAssertTrue(attention.allowsClearing)
    }
}
