import XCTest
@testable import LifeBoard

@MainActor
final class DayOpenAutoTests: XCTestCase {
    private var suiteName = ""

    override func setUp() async throws {
        suiteName = "DayOpenAutoTests.\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    /// Each call is a fresh screen over the same saved state.
    private func makeStore(
        reader: RecordedDayCloseReader,
        coordinator: RecordingScenarioCoordinator
    ) throws -> DayCloseStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        return DayCloseStore(
            reader: reader,
            scenarios: coordinator,
            day: DayCloseTestSupport.day,
            retrospectiveDay: DayCloseTestSupport.yesterday,
            calendar: DayCloseTestSupport.calendar,
            closureLog: DayLoopClosureLog(defaults: defaults),
            proposalSignalStore: SilentProposalSignalStore(),
            automaticStarts: DayOpenAutoStartLog(defaults: defaults)
        )
    }

    func testUndoOfAutomaticStartStays() async throws {
        let reader = RecordedDayCloseReader(receipts: DayCloseTestSupport.lowMorningUseRecords())
        let coordinator = RecordingScenarioCoordinator(reader: reader, appliedAt: DayCloseTestSupport.time(hour: 9))
        let store = try makeStore(reader: reader, coordinator: coordinator)

        await store.load()
        XCTAssertTrue(store.alreadyCommitted)
        XCTAssertTrue(store.startedAutomatically)

        await store.undoOpen()

        XCTAssertEqual(store.morningCommitPolicy, .zeroInteractionConfirmation)
        XCTAssertFalse(store.alreadyCommitted)
        XCTAssertFalse(store.startedAutomatically)

        let reopened = try makeStore(reader: reader, coordinator: coordinator)
        await reopened.load()

        XCTAssertFalse(reopened.alreadyCommitted)
        let appliedCount = await coordinator.appliedCount
        XCTAssertEqual(appliedCount, 1)
    }

    func testAutomaticStartIsStillNamedAfterReopening() async throws {
        let reader = RecordedDayCloseReader(receipts: DayCloseTestSupport.lowMorningUseRecords())
        let coordinator = RecordingScenarioCoordinator(reader: reader, appliedAt: DayCloseTestSupport.time(hour: 9))
        let first = try makeStore(reader: reader, coordinator: coordinator)
        await first.load()

        let reopened = try makeStore(reader: reader, coordinator: coordinator)
        await reopened.load()

        XCTAssertTrue(reopened.startedAutomatically)
        let appliedCount = await coordinator.appliedCount
        XCTAssertEqual(appliedCount, 1)
    }

    func testStartingByHandIsStillPossibleAfterUndoAndIsNotAutomatic() async throws {
        let reader = RecordedDayCloseReader(receipts: DayCloseTestSupport.lowMorningUseRecords())
        let coordinator = RecordingScenarioCoordinator(reader: reader, appliedAt: DayCloseTestSupport.time(hour: 9))
        let store = try makeStore(reader: reader, coordinator: coordinator)
        await store.load()
        await store.undoOpen()

        await store.commitOpen()

        XCTAssertTrue(store.alreadyCommitted)
        XCTAssertFalse(store.startedAutomatically)
    }
}
