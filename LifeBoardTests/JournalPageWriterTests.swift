import XCTest
@testable import LifeBoard

@MainActor
final class JournalPageWriterTests: XCTestCase {
    private var folders: [URL] = []

    override func tearDown() async throws {
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        folders = []
    }

    func testSaveUsesTheLatestTextNotTheLaggingDraft() async throws {
        let store = try await makeStore()
        let receipts = DurableReceiptStore(directory: makeFolder())
        let writer = JournalPageWriter()

        // One draft already on its way, a second still waiting out its pause.
        writer.flush("Third entr", promptID: nil, to: store)
        writer.schedule("Third entry about", promptID: nil, to: store)
        let saved = await writer.save("Third entry about sleep", promptID: nil, to: store, receipts: receipts)
        XCTAssertTrue(saved)
        XCTAssertEqual(store.today?.blocks.map(\.text), ["Third entry about sleep"])
        XCTAssertNil(store.draft)

        try await _Concurrency.Task.sleep(for: .milliseconds(500))
        await store.load()
        XCTAssertEqual(store.today?.blocks.map(\.text), ["Third entry about sleep"])
        XCTAssertNil(store.draft, "No late draft brings the old words back")
    }

    func testANewEntryIsNotMarkedEdited() async throws {
        let store = try await makeStore()
        await store.appendText("Third entry about sleep")
        let block = try XCTUnwrap(store.today?.blocks.first)
        XCTAssertFalse(JournalBlockTextEdit.isEdited(block))
        XCTAssertFalse(JournalBlockTextEdit.timestampLabel(for: block).contains("edited"))
    }

    private func makeStore() async throws -> JournalStore {
        let repository = try await TrackTestRepository.make()
        let store = try JournalTestStore.make(repository, scratch: makeFolder())
        await store.load()
        return store
    }

    private func makeFolder() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("JournalPageWriterTests-\(UUID().uuidString)", isDirectory: true)
        folders.append(url)
        return url
    }
}
