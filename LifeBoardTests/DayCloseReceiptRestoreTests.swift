import XCTest
@testable import LifeBoard

@MainActor
final class DayCloseReceiptRestoreTests: XCTestCase {
    private var suiteName = ""

    override func setUp() async throws {
        suiteName = "DayCloseReceiptRestoreTests.\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    private func makeStore(
        reader: RecordedDayCloseReader,
        retrospectiveDay: PlanningDay? = nil
    ) throws -> DayCloseStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        return DayCloseStore(
            reader: reader,
            scenarios: RecordingScenarioCoordinator(reader: reader, appliedAt: DayCloseTestSupport.time(hour: 9)),
            day: DayCloseTestSupport.day,
            retrospectiveDay: retrospectiveDay,
            calendar: DayCloseTestSupport.calendar,
            closureLog: DayLoopClosureLog(defaults: defaults),
            proposalSignalStore: SilentProposalSignalStore(),
            automaticStarts: DayOpenAutoStartLog(defaults: defaults)
        )
    }

    func testReopenedDayRestoresTimeAndUndo() async throws {
        let source = DayCloseScenarioBuilder.receiptSource(for: DayCloseTestSupport.day)
        let earlier = DayCloseTestSupport.appliedRecord(source: source, appliedAt: DayCloseTestSupport.time(hour: 19))
        let latest = DayCloseTestSupport.appliedRecord(source: source, appliedAt: DayCloseTestSupport.time(hour: 21))
        let reader = RecordedDayCloseReader(receipts: [latest, earlier])
        // Yesterday's close must never be mistaken for today's.
        await reader.add(DayCloseTestSupport.appliedRecord(
            source: DayCloseScenarioBuilder.receiptSource(for: DayCloseTestSupport.yesterday),
            appliedAt: DayCloseTestSupport.time(hour: 23)
        ))
        let store = try makeStore(reader: reader)

        await store.load()

        XCTAssertTrue(store.alreadyClosed)
        XCTAssertEqual(store.closedAt, DayCloseTestSupport.time(hour: 21))
        XCTAssertEqual(store.appliedReceipt?.id, latest.id)

        await store.undoClose()

        let undone = await reader.undoneReceipts
        XCTAssertEqual(undone, [latest.id])
    }

    func testUndoOfTheOnlyCloseReopensTheDay() async throws {
        let record = DayCloseTestSupport.appliedRecord(
            source: DayCloseScenarioBuilder.receiptSource(for: DayCloseTestSupport.day),
            appliedAt: DayCloseTestSupport.time(hour: 21)
        )
        let store = try makeStore(reader: RecordedDayCloseReader(receipts: [record]))
        await store.load()

        await store.undoClose()

        XCTAssertFalse(store.alreadyClosed)
        XCTAssertNil(store.closedAt)
        XCTAssertNil(store.appliedReceipt)
    }

    func testReopenedMorningCanStillBeUndone() async throws {
        let record = DayCloseTestSupport.appliedRecord(
            source: DayOpenScenarioBuilder.receiptSource(for: DayCloseTestSupport.day),
            appliedAt: DayCloseTestSupport.time(hour: 8)
        )
        let reader = RecordedDayCloseReader(receipts: [record])
        let store = try makeStore(reader: reader, retrospectiveDay: DayCloseTestSupport.yesterday)

        await store.load()
        XCTAssertEqual(store.openReceipt?.id, record.id)
        XCTAssertFalse(store.startedAutomatically)

        await store.undoOpen()

        let undone = await reader.undoneReceipts
        XCTAssertEqual(undone, [record.id])
        XCTAssertFalse(store.alreadyCommitted)
    }
}
