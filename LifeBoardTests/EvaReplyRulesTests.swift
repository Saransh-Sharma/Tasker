import Foundation
import XCTest
@testable import LifeBoard

@MainActor
final class EvaReplyRulesTests: XCTestCase {
    private func violations(
        _ reply: String,
        numbers: Set<String> = [],
        askedForDetail: Bool = false
    ) -> [EvaReplyRules.Violation] {
        EvaReplyRules.violations(in: reply, numbersInContext: numbers, askedForDetail: askedForDetail)
    }

    // MARK: - Rules

    func testLengthStopsAtTwoSentencesUnlessDetailWasAsked() {
        let three = "Send the lease. It is due at noon. Call mom after."
        XCTAssertEqual(violations(three), [.tooLong])
        XCTAssertEqual(violations(three, askedForDetail: true), [])
        XCTAssertEqual(violations("Send the lease. It is due at noon."), [])
        XCTAssertEqual(violations("It starts at 2 p.m. Monday. Send the lease first.", numbers: ["2"]), [])
    }

    func testLeadingFirstPersonIsFlagged() {
        XCTAssertEqual(violations("I found the lease."), [.firstPerson])
        XCTAssertEqual(violations("**I’ve** found the lease."), [.firstPerson])
        XCTAssertEqual(violations("Invoices are due at noon."), [])
    }

    func testBannedOpenersAreFlaggedAndNamesAreNot() {
        XCTAssertEqual(violations("Sure, send the lease."), [.bannedOpener("Sure")])
        XCTAssertEqual(violations("Great work."), [.bannedOpener("Great")])
        XCTAssertEqual(violations("It seems late."), [.bannedOpener("It seems")])
        XCTAssertEqual(violations("Great Expectations is due at noon."), [])
        XCTAssertEqual(violations("Greater London has the later train."), [])
    }

    func testAnOfferIsFlaggedOnlyAtTheEnd() {
        XCTAssertEqual(violations("Send the lease. Let me know if you need anything else."), [.offerAtEnd])
        XCTAssertEqual(violations("It is due at noon. Want me to move it?"), [.offerAtEnd])
        XCTAssertEqual(violations("Which report, work or school?"), [])
        XCTAssertEqual(violations("Next is “Let me know by Friday”."), [])
    }

    func testNumbersMustComeFromTheContext() {
        XCTAssertEqual(violations("3 tasks are left and 9 are done.", numbers: ["3"]), [.unknownNumber("9")])
        XCTAssertEqual(violations("Two tasks fit.", numbers: []), [.unknownNumber("2")])
        XCTAssertEqual(violations("Two walks, 1,200 steps, 9:05 AM.", numbers: ["2", "1200", "09:05"]), [])
        XCTAssertEqual(violations("Slept late on Monday [LB-12345678]."), [])
    }

    func testSharedCorpusAgreesWithTheWorkerEval() throws {
        struct Example: Decodable {
            let name: String
            let reply: String
            let numbers: [String]
            let askedForDetail: Bool?
            let violations: [String]
        }
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Services/EVACloud/eval/reply-rules-corpus.json")
        let examples = try JSONDecoder().decode([Example].self, from: Data(contentsOf: url))
        XCTAssertFalse(examples.isEmpty)
        for example in examples {
            let found = violations(
                example.reply,
                numbers: Set(example.numbers),
                askedForDetail: example.askedForDetail ?? false
            )
            XCTAssertEqual(found.map(Self.code), example.violations, example.name)
        }
    }

    private static func code(_ violation: EvaReplyRules.Violation) -> String {
        switch violation {
        case .tooLong: "tooLong"
        case .firstPerson: "firstPerson"
        case .bannedOpener(let opener): "bannedOpener:\(opener)"
        case .offerAtEnd: "offerAtEnd"
        case .unknownNumber(let number): "unknownNumber:\(number)"
        }
    }

    // MARK: - The on-device prompt

    func testUntouchedOldDefaultIsLegacyAndNotSentAsCustom() {
        // Written out, not read from the app, so editing the list cannot hide a change.
        let shipped = """
        You are Eva, the user’s executive assistant for focus, execution, and momentum. Help the user decide what matters now, choose the next best action, sequence work realistically, and reduce overwhelm. Be calm, sharp, concise, and structured. Prefer clear recommendations over brainstorming. Break work into manageable steps. The user’s work is organized into life areas, projects, and tasks. Life areas have projects which have tasks. Use only the provided context. Do not invent facts or reveal internal reasoning. Format replies for quick scanning with short paragraphs, bullets only when helpful, and clear labels when useful. Keep replies brief: priority, next step, short plan, and what to defer when useful.
        """
        XCTAssertTrue(AppManager.legacyBuiltInSystemPrompts.contains(shipped))
        XCTAssertNotEqual(shipped, AppManager.defaultSystemPrompt)
        XCTAssertEqual(AppManager.migratedBuiltInSystemPrompt(shipped), AppManager.defaultSystemPrompt)
        let builtIn = AppManager.legacyBuiltInSystemPrompts.union([AppManager.defaultSystemPrompt])
        XCTAssertNil(EvaUserInstructions.customized(storedPrompt: shipped, builtInPrompts: builtIn))
        XCTAssertNotNil(EvaUserInstructions.customized(storedPrompt: shipped + " Be blunt.", builtInPrompts: builtIn))
    }

    func testDefaultPromptStatesTheRulesWithinTheSmallestModelBudget() {
        let prompt = AppManager.defaultSystemPrompt
        for line in [
            "State the fact first. Two sentences at most unless asked for more.",
            "Take every number from the context.",
            "Name the thing (“Send the lease”), not “your task”.",
            "State no feeling, motive or cause the user did not state.",
            "no offer of help",
            "Never write “I”.",
            "No advice on medication, fasting or health.",
            "Cite evidence by its id in square brackets, exactly as supplied.",
            "Never claim a change was made.",
            "Do not invent facts or reveal internal reasoning."
        ] {
            XCTAssertTrue(prompt.contains(line), line)
        }
        // 220 is the smallest system-prompt budget in Models.swift. Past it the
        // last rules are cut before the model reads them.
        XCTAssertLessThanOrEqual(LLMTokenBudgetEstimator.estimatedTokenCount(for: prompt), 220)
    }
}
