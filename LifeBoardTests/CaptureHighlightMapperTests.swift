import UIKit
import XCTest
@testable import LifeBoard

/// The words tinted in the field are the ones the chips came from.
@MainActor
final class CaptureHighlightMapperTests: XCTestCase {
    func testRangesSurviveEmojiAndLeadingSpace() {
        XCTAssertEqual(words(in: "  🎉👩‍👧 Call mom tomorrow 3pm"), ["tomorrow", "3pm"])
    }

    func testDismissedRangeIsNotHighlighted() throws {
        let text = "Call mom tomorrow 3pm #family"
        let chip = InterpretationChip(label: "Tomorrow", systemImage: "calendar", sourceTexts: ["tomorrow", "3pm"])
        let dismissal = try XCTUnwrap(CaptureDismissal(chip: chip, in: text))
        XCTAssertEqual(words(in: text, dismissing: [dismissal]), ["#family"])
    }

    func testPaintingUnderlinesOnlyTheWords() {
        let text = "Call mom tomorrow"
        let view = UITextView()
        view.text = text

        CaptureHighlightPainter.paint(
            CaptureHighlightMapper.highlights(for: text),
            on: view,
            palette: CaptureHighlightMapper.palette
        )

        XCTAssertEqual(view.text, text)
        XCTAssertNil(view.textStorage.attribute(.underlineStyle, at: 0, effectiveRange: nil))
        XCTAssertNotNil(view.textStorage.attribute(.underlineStyle, at: 9, effectiveRange: nil))
        XCTAssertNil(view.typingAttributes[.underlineStyle], "The next word is plain")

        CaptureHighlightPainter.paint([], on: view, palette: CaptureHighlightMapper.palette)
        XCTAssertNil(view.textStorage.attribute(.underlineStyle, at: 9, effectiveRange: nil))
    }

    func testHighlightingIsOn() {
        XCTAssertTrue(V2FeatureFlags.captureHighlightingV1Enabled)
    }

    private func words(in text: String, dismissing dismissals: [CaptureDismissal] = []) -> [String] {
        CaptureHighlightMapper.highlights(for: text, dismissing: dismissals)
            .map { (text as NSString).substring(with: $0.range) }
    }
}
