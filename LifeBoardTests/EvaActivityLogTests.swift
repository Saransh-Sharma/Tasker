import XCTest
@testable import LifeBoard

final class EvaActivityLogTests: XCTestCase {
    private let calendar = Calendar.current

    private func entry(_ prompt: String, at date: Date) -> EvaAppliedRunHistoryEntry {
        EvaAppliedRunHistoryEntry(
            runID: UUID(), threadID: "thread", prompt: prompt, summary: "", appliedCards: [],
            discardedCardCount: 0, contextReceipt: EvaContextReceipt(sources: ["Inbox"]),
            appliedAt: date, undoExpiresAt: date.addingTimeInterval(1_800),
            status: AssistantCardStatus.applied.rawValue,
            undoStatus: AssistantCardStatus.undoAvailable.rawValue
        )
    }

    func testUndoUpdatesEntryAndGroupsByDay() throws {
        let suite = "EvaActivityLogTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = EvaAppliedRunHistoryStore(defaults: defaults)

        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 18, hour: 12)))
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: now))
        let lastWeek = try XCTUnwrap(calendar.date(byAdding: .day, value: -7, to: now))
        let morning = try XCTUnwrap(calendar.date(bySettingHour: 9, minute: 30, second: 0, of: now))
        let undoneAt = try XCTUnwrap(calendar.date(bySettingHour: 9, minute: 41, second: 0, of: now))
        let undone = entry("Move the review", at: morning)
        let kept = entry("Add a dentist task", at: now)
        [entry("Old", at: lastWeek), entry("Before", at: yesterday), undone, kept].forEach(store.record)

        store.markUndone(runID: undone.runID, at: undoneAt)

        let days = EvaAppliedRunHistoryDay.grouping(store.entries(), now: now, calendar: calendar)
        XCTAssertEqual(days.map(\.title), [
            "Today", "Yesterday", lastWeek.formatted(date: .abbreviated, time: .omitted)
        ])
        XCTAssertEqual(days.first?.entries.map(\.prompt), ["Add a dentist task", "Move the review"])

        let stored = try XCTUnwrap(days.first?.entries.last)
        XCTAssertEqual(stored.undoneAt, undoneAt)
        XCTAssertEqual(
            stored.statusLine(now: now),
            "Undone · \(undoneAt.formatted(date: .omitted, time: .shortened))"
        )
        XCTAssertFalse(try XCTUnwrap(days.first?.entries.first).statusLine(now: now).contains("Undone"))
    }
}
