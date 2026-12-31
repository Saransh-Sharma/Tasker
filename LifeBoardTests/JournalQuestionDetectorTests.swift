import XCTest
@testable import LifeBoard

final class JournalQuestionDetectorTests: XCTestCase {
    func testJournalQuestionsAreRecognised() {
        for question in [
            "What does my journal say about sleep?",
            "Summarise my diary from June",
            "Show my last entry",
            "Which entries mention Maya?",
            "What have I written about work?",
            "What I wrote on Tuesday",
            "Any notes in my JOURNAL?"
        ] {
            XCTAssertTrue(JournalQuestionDetector.isAboutJournal(question), question)
        }
    }

    func testOtherQuestionsAreNot() {
        for question in [
            "",
            "What is due today?",
            "Find my notes from Monday",
            "What have I written in my notes?",
            "Who wrote Dune?",
            "Plan my journey"
        ] {
            XCTAssertFalse(JournalQuestionDetector.isAboutJournal(question), question)
        }
    }
}
