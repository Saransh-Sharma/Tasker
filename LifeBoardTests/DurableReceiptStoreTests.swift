@preconcurrency import CoreData
import LifeBoardUI
import XCTest
@testable import LifeBoard

@MainActor
final class DurableReceiptStoreTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "/")
    private var now = Date(timeIntervalSince1970: 1_790_000_000)
    private var createdFiles: [URL] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DurableReceiptStoreTests-\(UUID().uuidString)", isDirectory: true)
        JournalRemovedContent.items = [:]
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        for url in createdFiles { try? FileManager.default.removeItem(at: url) }
        createdFiles = []
        JournalRemovedContent.items = [:]
    }

    // MARK: Store

    func testRestoresAppliedReceipt() {
        let receipt = makeReceipt(detail: "Tomorrow")
        makeReceiptStore().add(receipt)

        let restored = makeReceiptStore()
        XCTAssertEqual(restored.latest(for: .plan), receipt)
        XCTAssertNil(restored.latest(for: .journal))
    }

    func testANewReceiptReplacesTheFeaturesLastOne() {
        let store = makeReceiptStore()
        let first = makeReceipt()
        let second = makeReceipt()
        store.add(first)
        XCTAssertEqual(store.add(second), [first])
        XCTAssertEqual(store.latest(for: .plan), second)
    }

    func testExpiredReceiptIsPurged() {
        let receipt = makeReceipt()
        makeReceiptStore().add(receipt)

        now += DurableReceipt.defaultLifetime
        let store = makeReceiptStore()
        XCTAssertNil(store.latest(for: .plan))
        XCTAssertEqual(store.purgeExpired(source: .journal), [], "Another feature’s receipt is not ours to end")
        XCTAssertEqual(store.purgeExpired(now: now), [receipt])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    func testCorruptFileIsEmpty() throws {
        let url = makeReceiptStore().fileURL
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)

        let store = makeReceiptStore()
        XCTAssertNil(store.latest(for: .plan))
        let receipt = makeReceipt()
        store.add(receipt)
        XCTAssertEqual(makeReceiptStore().latest(for: .plan), receipt)
    }

    func testLateUndoIsRefusedWhenChanged() async {
        let store = makeReceiptStore()
        let receipt = makeReceipt()
        store.add(receipt)

        var performed = false
        let outcome = await store.undo(receipt.id, stillCurrent: { false }, perform: { performed = true; return true })
        XCTAssertEqual(outcome, .changedSince)
        XCTAssertFalse(performed)
        XCTAssertNil(makeReceiptStore().latest(for: .plan))
    }

    func testAFailedUndoKeepsTheReceipt() async {
        let store = makeReceiptStore()
        let receipt = makeReceipt()
        store.add(receipt)

        let failed = await store.undo(receipt.id, stillCurrent: { true }, perform: { false })
        XCTAssertEqual(failed, .failed)
        XCTAssertEqual(store.latest(for: .plan), receipt)
        let undone = await store.undo(receipt.id, stillCurrent: { true }, perform: { true })
        XCTAssertEqual(undone, .undone)
        XCTAssertNil(store.latest(for: .plan))
    }

    func testAReceiptIsAnnouncedOnce() {
        let id = UUID()
        XCTAssertTrue(ReceiptAnnouncements.claim(id))
        XCTAssertFalse(ReceiptAnnouncements.claim(id))
    }

    // MARK: Journal

    func testNoUserTextInTheFile() async throws {
        let marker = "PRIVATEMARKER"
        let journal = try makeJournal(try makeRepository())
        let receipts = makeReceiptStore()

        let saved = await journal.saveEntry(marker, promptID: nil, receipts: receipts)
        XCTAssertTrue(saved)
        try assertFile(of: receipts, contains: "Entry saved", butNot: marker)

        let entry = try XCTUnwrap(journal.today?.blocks.first)
        await journal.deleteEntry(dayID: entry.dayID, blockID: entry.id, receipts: receipts)
        try assertFile(of: receipts, contains: "Entry deleted", butNot: marker)

        await journal.saveEntry(marker, promptID: nil, receipts: receipts)
        let day = try XCTUnwrap(journal.today)
        await journal.deleteDay(day, receipts: receipts)
        try assertFile(of: receipts, contains: "Day deleted", butNot: marker)
    }

    func testReenteringTheJournalStillOffersUndo() async throws {
        let repository = try makeRepository()
        let receipts = makeReceiptStore()
        let first = try makeJournal(repository)
        await first.saveEntry("Kept", promptID: nil, receipts: receipts)
        let day = try XCTUnwrap(first.today)
        await first.deleteDay(day, receipts: receipts)

        let second = try makeJournal(repository)
        await second.load()
        second.settleReceipts(in: receipts)
        let receipt = try XCTUnwrap(receipts.latest(for: .journal))
        let outcome = await second.undo(receipt, receipts: receipts)
        XCTAssertEqual(outcome, .undone)
        XCTAssertEqual(second.today?.blocks.map(\.text), ["Kept"])
    }

    func testUndoOfASavedEntryWorksAfterRelaunchUntilItIsEdited() async throws {
        now = Date()
        let repository = try makeRepository()
        let journal = try makeJournal(repository)
        await journal.saveEntry("First", promptID: nil, receipts: receiptsClockedNow())

        let relaunched = try makeJournal(repository)
        let receipts = receiptsClockedNow()
        let receipt = try XCTUnwrap(receipts.latest(for: .journal))
        await relaunched.load()
        let entry = try XCTUnwrap(relaunched.today?.blocks.first)
        let edited = await relaunched.updateBlockText(dayID: entry.dayID, blockID: entry.id, text: "Second")
        XCTAssertTrue(edited)

        let refused = await relaunched.undo(receipt, receipts: receipts)
        XCTAssertEqual(refused, .changedSince)
        XCTAssertEqual(relaunched.today?.blocks.map(\.text), ["Second"])
    }

    func testADeleteIsFinalAfterRelaunch() async throws {
        let repository = try makeRepository()
        let journal = try makeJournal(repository)
        let (day, audio) = try await seedRecording(in: repository, journal: journal)
        await journal.deleteDay(day, receipts: makeReceiptStore())
        XCTAssertTrue(exists(audio), "The recording waits for the receipt")

        JournalRemovedContent.items = [:]
        let receipts = makeReceiptStore()
        XCTAssertNotNil(receipts.latest(for: .journal))
        let relaunched = try makeJournal(repository)
        await relaunched.load()
        relaunched.settleReceipts(in: receipts)
        XCTAssertNil(receipts.latest(for: .journal), "No Undo is offered that cannot work")
        XCTAssertFalse(exists(audio))
    }

    func testExpiryWhileTheJournalIsClosedPurgesItsRecording() async throws {
        let repository = try makeRepository()
        let receipts = makeReceiptStore()
        let journal = try makeJournal(repository)
        let (day, audio) = try await seedRecording(in: repository, journal: journal)
        await journal.deleteDay(day, receipts: receipts)

        now += DurableReceipt.defaultLifetime
        // Another caller may notice first; the journal still cleans up.
        receipts.purgeExpired()
        XCTAssertTrue(exists(audio))
        await journal.load()
        journal.settleReceipts(in: receipts)
        XCTAssertFalse(exists(audio))
        XCTAssertTrue(JournalRemovedContent.items.isEmpty)
    }

    // MARK: Helpers

    private func makeReceiptStore() -> DurableReceiptStore {
        DurableReceiptStore(directory: directory, clock: { self.now })
    }

    /// Entry times come from the real clock, so an edit check needs it too.
    private func receiptsClockedNow() -> DurableReceiptStore {
        DurableReceiptStore(directory: directory)
    }

    private func makeReceipt(detail: String? = nil) -> DurableReceipt {
        DurableReceipt(source: .plan, message: "Moved to Tomorrow", detail: detail, appliedAt: now, undoToken: "{}")
    }

    private func assertFile(
        of store: DurableReceiptStore, contains message: String, butNot marker: String, line: UInt = #line
    ) throws {
        let written = String(decoding: try Data(contentsOf: store.fileURL), as: UTF8.self)
        XCTAssertTrue(written.contains(message), line: line)
        XCTAssertFalse(written.contains(marker), line: line)
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private func seedRecording(
        in repository: CoreDataLifeBoardPhaseIIRepository, journal: JournalStore
    ) async throws -> (JournalDayValue, URL) {
        let audio = try JournalAudioFiles.newRecordingURL()
        try Data("audio".utf8).write(to: audio)
        createdFiles.append(audio)
        var day = JournalDayValue(day: Calendar.current.startOfDay(for: Date()))
        let media = JournalMediaValue(
            dayID: day.id, kind: .audio, relativePath: audio.lastPathComponent,
            duration: 3, syncPolicy: .protectedLocalOnly
        )
        day.media = [media]
        day.blocks = [JournalBlockValue(dayID: day.id, kind: .audio, mediaID: media.id, ordinal: 0)]
        try await repository.saveJournalDay(day)
        await journal.load()
        return (day, audio)
    }

    private func makeJournal(_ repository: CoreDataLifeBoardPhaseIIRepository) throws -> JournalStore {
        JournalStore(
            repository: repository,
            derivedIndex: NoJournalIndex(),
            reflectionRepository: try LocalWeeklyReflectionHistoryRepository(rootURL: directory),
            proactiveRepository: try LocalProactiveReflectionRepository(rootURL: directory)
        )
    }

    private func makeRepository() throws -> CoreDataLifeBoardPhaseIIRepository {
        let model = try XCTUnwrap(NSManagedObjectModel(
            contentsOf: try PersistenceTestModel.url().appendingPathComponent("TaskModelV3_BehaviorFlagship.mom")
        ))
        let container = NSPersistentContainer(name: "DurableReceipts-\(UUID().uuidString)", managedObjectModel: model)
        container.persistentStoreDescriptions = ["CloudSync", "LocalOnly"].map { configuration in
            let description = NSPersistentStoreDescription()
            description.type = NSInMemoryStoreType
            description.configuration = configuration
            description.url = URL(fileURLWithPath: "/dev/null/\(configuration)-\(UUID().uuidString)")
            // Synchronous, so both stores are open when the call returns.
            description.shouldAddStoreAsynchronously = false
            return description
        }
        var loadError: (any Error)?
        container.loadPersistentStores { _, error in
            if let error { loadError = error }
        }
        if let loadError { throw loadError }
        return CoreDataLifeBoardPhaseIIRepository(container: container)
    }
}

private actor NoJournalIndex: JournalDerivedIndexRepository {
    func rebuild(entries: [JournalEntrySnapshot]) async throws {}
    func upsert(entry: JournalEntrySnapshot) async throws {}
    func remove(entryID: UUID) async throws {}
    func search(query: String, limit: Int) async throws -> [JournalEvidenceReference] { [] }
    func invalidate() async throws {}
}
