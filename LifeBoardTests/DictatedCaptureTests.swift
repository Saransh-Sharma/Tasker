import XCTest
@testable import LifeBoard

/// Dictation ends in the field, read like typed text, and is sent from there.
@MainActor
final class DictatedCaptureTests: XCTestCase {
    func testReviewedDictationSavesInPlace() async throws {
        let composer = LifeThreadComposerCoordinator()
        composer.beginDictating()
        composer.finishDictating(composedText: "Dentist tomorrow 3pm")

        XCTAssertEqual(composer.draftText, "Dentist tomorrow 3pm")
        XCTAssertEqual(composer.state, .focused, "Nothing is sent when recording stops")

        let resolution = await TaskCaptureIntentAdapter().resolve(
            .init(text: composer.draftText, destination: .home, inputSource: composer.lastInputSource)
        )
        guard case .captureDraft(let draft)? = resolution else { return XCTFail("Expected a task") }
        XCTAssertEqual(draft.seed?.inputSource, .dictated)
        composer.showInterpretation(for: draft)

        let interpretation = try XCTUnwrap(composer.interpretation)
        XCTAssertEqual(interpretation.label, "Add task")
        XCTAssertEqual(interpretation.chips.first?.systemImage, "calendar")
        XCTAssertTrue(QuickCaptureSavePolicy.canSaveInPlace(draft.seed))
    }

    /// The same limits as typing: a question is still not a task.
    func testDictatedQuestionIsNotSaved() {
        let text = "What is on tomorrow"
        XCTAssertFalse(QuickCaptureSavePolicy.canSaveInPlace(
            CaptureSeed(rawText: text, parsedCapture: TaskCaptureParser.parse(text), inputSource: .dictated)
        ))
    }
}
