import XCTest
@testable import LifeBoard

/// "First one done." is for something completed. Every composer used to post
/// it on save, so creating a goal, a target or a pause lit it.
final class FirstCompletionPostersTests: XCTestCase {
    /// Add a file here only when what it posts is a completed task, habit,
    /// routine or dose.
    func testOnlyCompletionsPostTheFirstOfTheDay() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("LifeBoard")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var posters: Set<String> = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            if source.contains("name: .lifeboardDailyCommitment") || source.contains("FirstLightCommitment.record") {
                posters.insert(file.lastPathComponent)
            }
        }
        XCTAssertEqual(posters, [
            "CompleteTaskDefinitionUseCase.swift", "HabitBoardViewModel.swift", "FirstLightGate.swift",
            "HomeLifeOSProjectionStore.swift", "PlanStore.swift", "TrackFoundationStoreRoutines.swift",
            "TrackStoreMedication.swift", "TrackFoundationStore.swift"
        ])
        XCTAssertEqual(FirstLightCommitment.Source.allCases, [.habit, .task, .routine, .dose])
    }
}

@MainActor
final class CompletionFeedbackTests: XCTestCase {
    func testOnlyANewTakenDoseCounts() {
        XCTAssertTrue(FirstLightCommitment.countsAsDose(.taken, previous: .scheduled))
        XCTAssertTrue(FirstLightCommitment.countsAsDose(.taken, previous: nil))
        XCTAssertFalse(FirstLightCommitment.countsAsDose(.taken, previous: .taken))
        XCTAssertFalse(FirstLightCommitment.countsAsDose(.snoozed, previous: .scheduled))
        XCTAssertFalse(FirstLightCommitment.countsAsDose(.skipped, previous: .scheduled))
    }

    func testOnlyOneWindowCanClaimTheSameDay() async throws {
        let name = "FirstLightRace." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let gate = FirstLightGate(defaults: defaults)
        let date = Date()
        let count = await withTaskGroup(of: Bool.self, returning: Int.self) { group in
            for _ in 0..<24 { group.addTask { gate.claim(now: date) } }
            var total = 0
            for await won in group { if won { total += 1 } }
            return total
        }
        XCTAssertEqual(count, 1)
    }

    func testRapidCompletionsKeepTargetsStillAndTickOnlySuccessfulRows() {
        let first = row(), second = row(), third = row()
        var run = HomeCompletionRun()
        XCTAssertTrue(run.begin(first.id, visible: [first, second, third]))
        XCTAssertFalse(run.begin(first.id, visible: [first, second, third]))
        XCTAssertTrue(run.begin(second.id, visible: [second, third]))
        run.finish(second.id, persisted: true)
        XCTAssertFalse(run.canSettle)
        XCTAssertEqual(run.rows, [first, second, third])
        run.finish(first.id, persisted: false)
        XCTAssertEqual(run.saved, [second.id])
        XCTAssertTrue(run.canSettle)
        run.restored([second.id])
        XCTAssertTrue(run.saved.isEmpty)
        run.reset()
        XCTAssertNil(run.rows)
    }

    func testUndoKeepsNewerReceiptAndIgnoresAnOldVersionOfTheSameRow() {
        let a = row(), b = row(), first = UUID(), second = UUID(), third = UUID()
        var history = HomeCompletionHistory()
        history.update(a, receiptID: first, isComplete: true)
        history.update(b, receiptID: second, isComplete: true)
        XCTAssertEqual(history.task(for: first), a)
        history.reversed(first)
        XCTAssertEqual(history.latest?.task, b)
        history.update(a, receiptID: third, isComplete: true)
        XCTAssertNil(history.task(for: first))
        history.reversed(third)
        XCTAssertEqual(history.latest?.receiptID, second)
        history.update(b, receiptID: UUID(), isComplete: false)
        XCTAssertNil(history.latest)
    }

    func testCaretFollowsTheEditedDateAndTimeWithoutTouchingTheNextWord() throws {
        let text = "  🎉👩‍👧 Call mom tomorrow 3pm #family"
        let end = try XCTUnwrap(ComposerFactCaret.index(after: .when, in: text))
        XCTAssertEqual(String(text[end...]), " #family")
        let chip = InterpretationChip(label: "Tomorrow", systemImage: "calendar", sourceTexts: ["tomorrow", "3pm"])
        let dismissal = try XCTUnwrap(CaptureDismissal(chip: chip, in: text))
        XCTAssertNil(ComposerFactCaret.index(after: .when, in: text, dismissing: [dismissal]))
        XCTAssertNil(ComposerFactCaret.index(after: .duration, in: text))
    }

    private func row() -> PlanningTaskSummary {
        let id = UUID()
        return PlanningTaskSummary(id: id, title: "Call", metadata: PlanningTaskMetadata(taskID: id))
    }
}
