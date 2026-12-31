import XCTest
@testable import LifeBoard

/// Habit detail saves every field it lets a person edit.
final class HabitDetailTargetAutosaveTests: XCTestCase {
    func testATargetEditIsSaved() {
        let saved = draft()

        var edited = saved
        edited.targetConfig.target = .quantitative(value: 8, unit: "glasses")
        XCTAssertEqual(edited.autosaveDebounce(since: saved), true, "The amount dial waits for a pause")

        var smaller = saved
        smaller.targetConfig.minimumTarget = .quantitative(value: 2, unit: "glasses")
        XCTAssertEqual(smaller.autosaveDebounce(since: saved), true)
    }

    func testChoicesSaveAtOnceAndTypingWaits() {
        let saved = draft()

        var cadence = saved
        cadence.cadence = .interval(days: 3)
        XCTAssertEqual(cadence.autosaveDebounce(since: saved), false)

        var title = saved
        title.title = "Read a chapter"
        XCTAssertEqual(title.autosaveDebounce(since: saved), true)
    }

    func testNothingStoredChangedSavesNothing() {
        let saved = draft()
        XCTAssertNil(saved.autosaveDebounce(since: saved))

        var searching = saved
        searching.iconSearchQuery = "book"
        searching.targetConfig.notes = "Copied from the habit on save"
        XCTAssertNil(searching.autosaveDebounce(since: saved))
    }

    private func draft() -> HabitEditorDraft {
        HabitEditorDraft(row: HabitLibraryRow(
            habitID: UUID(), title: "Read", kind: .positive, trackingMode: .dailyCheckIn, lifeAreaID: UUID(),
            lifeAreaName: "Mind", isPaused: false, isArchived: false, currentStreak: 0, bestStreak: 0
        ))
    }
}
