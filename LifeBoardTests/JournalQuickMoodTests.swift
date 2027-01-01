import XCTest
@testable import LifeBoard

@MainActor
final class JournalQuickMoodTests: XCTestCase {
    private var scratch: URL?

    override func tearDown() async throws {
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
        scratch = nil
    }

    func testMoodWriteRollsBackWithoutChangingLegacyCheckIns() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try makeStore(repository)
        await store.load()
        let saved = await store.appendMood(.anxious, energy: 2)
        let legacy = try XCTUnwrap(saved)
        let token = UUID()
        store.setSearchAccess(false)
        let blocked = await store.appendMood(.happy, energy: nil, feeling: .good, submissionID: token)
        XCTAssertNil(blocked)
        store.setSearchAccess(true)
        let first = await store.appendMood(.happy, energy: nil, feeling: .good, submissionID: token)
        let second = await store.appendMood(.happy, energy: nil, feeling: .good, submissionID: token)
        XCTAssertEqual(first?.checkInID, second?.checkInID)
        XCTAssertEqual(store.today?.blocks.map(\.mood), [.anxious, .happy])
        XCTAssertEqual(store.today?.blocks.last?.promptID, FolioFeeling.good.promptID)
        let records = try await repository.fetchMoodCheckIns(from: nil, to: nil)
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records.first(where: { $0.id == legacy.checkInID })?.energy, 2)
        XCTAssertEqual(records.filter { $0.mood == .happy }.map(\.id), [try XCTUnwrap(first).checkInID])
        XCTAssertEqual(FolioFeeling.allCases.map(\.pose), ["angry", "sad", "idle", "happy", "love"])
    }

    func testFollowUpUpdatesSameCheckIn() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try makeStore(repository)
        await store.load()

        let saved = await store.appendMood(.calm, energy: nil)
        let entry = try XCTUnwrap(saved)
        let updated = await store.updateMood(entry, energy: 4, reasons: ["work", "Long walk"])
        XCTAssertTrue(updated)

        let checkIns = try await repository.fetchMoodCheckIns(from: nil, to: nil)
        XCTAssertEqual(checkIns.map(\.id), [entry.checkInID], "One check-in, not two")
        XCTAssertEqual(checkIns.first?.mood, .calm)
        XCTAssertEqual(checkIns.first?.energy, 4)

        let blocks = store.today?.blocks ?? []
        XCTAssertEqual(blocks.map(\.id), [entry.blockID])
        XCTAssertEqual(blocks.first?.energy, 4)
        XCTAssertEqual(JournalMoodReasons.decode(blocks.first?.text), ["work", "long walk"])
        XCTAssertEqual(store.today?.representativeCheckInID, entry.checkInID)
    }

    func testUndoAfterTheFollowUpLeavesNoCheckIn() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try makeStore(repository)
        await store.load()

        let saved = await store.appendMood(.tired, energy: nil)
        let entry = try XCTUnwrap(saved)
        await store.updateMood(entry, energy: nil, reasons: ["sleep"])
        let undone = await store.undoMood(entry)
        XCTAssertTrue(undone)

        let late = await store.updateMood(entry, energy: 2, reasons: [])
        XCTAssertFalse(late, "A removed check-in does not come back")
        let checkIns = try await repository.fetchMoodCheckIns(from: nil, to: nil)
        XCTAssertTrue(checkIns.isEmpty)
        XCTAssertEqual(store.today?.blocks.count ?? 0, 0)
    }

    func testAPhotoGoesToTheDayThatAsked() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try makeStore(repository)
        let yesterday = Calendar.current.startOfDay(for: Date().addingTimeInterval(-86_400))
        var day = JournalDayValue(day: yesterday)
        day.blocks = [JournalBlockValue(dayID: day.id, kind: .text, text: "Before")]
        try await repository.saveJournalDay(day)
        await store.load()

        let receipts = DurableReceiptStore(directory: scratch?.appendingPathComponent("Receipts", isDirectory: true))
        await store.addPhotos([Data([1])], to: day.id, receipts: receipts)

        XCTAssertNil(store.today)
        XCTAssertEqual(store.allDays.first(where: { $0.id == day.id })?.blocks.map(\.kind), [.text, .photo])
    }

    private func makeStore(_ repository: any PhaseIIRepository) throws -> JournalStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("JournalQuickMoodTests-\(UUID().uuidString)", isDirectory: true)
        scratch = root
        return try JournalTestStore.make(repository, scratch: root)
    }
}
