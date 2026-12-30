import XCTest
@testable import LifeBoard

/// A Settings search result opens at its row, once.
@MainActor
final class SettingsRowRevealTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testQuietOpensAtQuietHoursOnce() throws {
        let reveal = SettingsRowReveal()
        reveal.request(try row("quiet"), now: now)
        XCTAssertNil(reveal.take(on: .calendar, now: now), "Another page is not the one asked for")
        XCTAssertEqual(reveal.take(on: .reminders, now: now), "settings.notifications.quietHours.row")
        XCTAssertNil(reveal.take(on: .reminders, now: now), "The next visit opens at the top")
    }

    func testALaterVisitDoesNotJump() throws {
        let reveal = SettingsRowReveal()
        reveal.request(try row("quiet"), now: now)
        XCTAssertNil(reveal.take(on: .reminders, now: now.addingTimeInterval(60)))
        XCTAssertNil(reveal.take(on: .reminders, now: now), "It was dropped, not kept")
    }

    func testAResultThatOpensAPageDropsTheRowBefore() throws {
        let reveal = SettingsRowReveal()
        reveal.request(try row("quiet"), now: now)
        reveal.request(try XCTUnwrap(SettingsRowCatalog.pages.first { $0.page == .reminders }), now: now)
        XCTAssertNil(reveal.take(on: .reminders, now: now))

        reveal.request(try XCTUnwrap(SettingsRowCatalog.all.first { $0.opens == .models }), now: now)
        XCTAssertNil(reveal.take(on: .advanced, now: now))
        XCTAssertEqual(reveal.requestID, 3)
    }

    /// The app-wide search hands over the same row as the Settings search.
    func testASearchHitKnowsItsRow() async throws {
        let query = try XCTUnwrap(SearchQuery("quiet"))
        let hit = try await SettingSearchSource().hits(for: query).first
        XCTAssertEqual(hit?.settingsRow?.id, "settings.notifications.quietHours.row")
    }

    func testTheFooterNamesWhatStillArrives() {
        let arrives = "Habit, tracker, fasting, focus and medicine reminders still arrive."
        XCTAssertEqual(SettingsFacts.quietHoursFooter(holdsTaskAlerts: true, holdsDailySummaries: false), arrives)
        XCTAssertEqual(SettingsFacts.quietHoursFooter(holdsTaskAlerts: false, holdsDailySummaries: true), arrives)
        XCTAssertEqual(
            SettingsFacts.quietHoursFooter(holdsTaskAlerts: false, holdsDailySummaries: false),
            "Quiet hours don’t apply to any notifications yet."
        )
    }

    private func row(_ query: String) throws -> SettingsRowEntry {
        try XCTUnwrap(SettingsRowCatalog.search(query, facts: [:]).first)
    }
}
