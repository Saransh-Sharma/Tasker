import Foundation

/// Whether a question is about the journal, so Eva only mentions a closed
/// journal when it matters to the answer.
enum JournalQuestionDetector {
    private static let journalWords: Set<String> = [
        "journal", "journals", "journaled", "journaling", "diary", "diaries"
    ]
    private static let entryWords: Set<String> = ["entry", "entries"]
    private static let writingWords: Set<String> = ["wrote", "written"]
    private static let noteWords: Set<String> = ["note", "notes"]

    static func isAboutJournal(_ query: String) -> Bool {
        let words = Set(query.lowercased().split { $0.isLetter == false }.map(String.init))
        if words.isDisjoint(with: journalWords) == false { return true }
        // Notes are their own thing: "what I wrote in my notes" is not a
        // journal question.
        guard words.isDisjoint(with: noteWords) else { return false }
        if words.isDisjoint(with: entryWords) == false { return true }
        // "What have I written about rest", not "who wrote Dune".
        return words.contains("i") && words.isDisjoint(with: writingWords) == false
    }
}
