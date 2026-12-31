import XCTest
@testable import LifeBoard

final class EvaCalendarSelectionTests: XCTestCase {
    func testOnlyChosenCalendarsAreRead() {
        XCTAssertEqual(
            EvaCalendarSelection.calendarIDs(available: ["work", "home"], selected: ["work"]),
            ["work"]
        )
    }

    func testUnknownSelectedIDsAreIgnored() {
        XCTAssertEqual(
            EvaCalendarSelection.calendarIDs(available: ["work", "home"], selected: ["work", "removed"]),
            ["work"]
        )
        XCTAssertEqual(
            EvaCalendarSelection.calendarIDs(available: ["work", "home"], selected: ["removed"]),
            []
        )
    }

    /// Mirrors `SettingsViewModel.calendarStatusSummary`, which shows "None"
    /// when `selectedCalendarIDs.isEmpty`.
    func testEmptySelectionFollowsSettings() {
        XCTAssertEqual(
            EvaCalendarSelection.calendarIDs(available: ["work", "home"], selected: []),
            []
        )
    }

    func testProjectionFetchesOnlyChosenCalendars() async {
        let provider = makeProvider()

        _ = await EvaTurnContextAssembler.calendarProjection(
            now: Date(), repository: provider, selectedCalendarIDs: ["work"]
        )

        XCTAssertEqual(provider.fetchEventsCallCount, 1)
        XCTAssertEqual(provider.lastRequestedCalendarIDs, ["work"])
    }

    func testProjectionFetchesNothingWithoutAChoice() async {
        let provider = makeProvider()

        let projection = await EvaTurnContextAssembler.calendarProjection(
            now: Date(), repository: provider, selectedCalendarIDs: []
        )

        XCTAssertEqual(provider.fetchEventsCallCount, 0)
        XCTAssertTrue(projection.records.isEmpty)
    }

    private func makeProvider() -> CalendarEventsProviderStub {
        let provider = CalendarEventsProviderStub()
        provider.calendarsResult = .success(["work", "home"].map { id in
            CalendarSourceSnapshot(
                id: id,
                title: id,
                sourceTitle: "iCloud",
                colorHex: "#007AFF",
                allowsContentModifications: true
            )
        })
        return provider
    }
}
