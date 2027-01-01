import SwiftUI
import XCTest
@testable import LifeBoard

@MainActor
final class JournalVoiceEntryTests: XCTestCase {
    private var scratch = URL(fileURLWithPath: "/")
    private var createdFiles: [URL] = []

    override func setUp() async throws {
        scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("JournalVoiceEntryTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: scratch)
        for url in createdFiles { try? FileManager.default.removeItem(at: url) }
        createdFiles = []
    }

    func testDictationFinalResultPreservesManualCorrection() throws {
        let original = "Call Dad Friday at three"
        let selected = try XCTUnwrap(original.range(of: "Dad"))
        var edit = DictationInsertion(original, selection: TextSelection(range: selected))
        XCTAssertEqual(edit.replacingSpeech(with: "Mom"), "Call Mom Friday at three")
        XCTAssertEqual(edit.caret, 8)
        edit.corrected("Call Mom Friday at 3 PM")
        XCTAssertEqual(edit.replacingSpeech(with: "Dad"), "Call Mom Friday at 3 PM")
        XCTAssertEqual(edit.replacingSpeech(with: ""), "Call Mom Friday at 3 PM")
        XCTAssertNil(edit.caret)
        XCTAssertEqual(edit.original, original)
    }

    func testAddToEntryKeepsAudio() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try JournalTestStore.make(repository, scratch: scratch)
        // Written long enough ago that time alone would start a new entry.
        let start = Calendar.current.startOfDay(for: Date())
        var day = JournalDayValue(day: start)
        let written = Date().addingTimeInterval(-5 * 3_600)
        day.blocks = [
            JournalBlockValue(dayID: day.id, kind: .text, text: "Before", createdAt: written, updatedAt: written)
        ]
        try await repository.saveJournalDay(day)
        await store.load()
        let audio = try makeAudioFile()
        let entry = try XCTUnwrap(store.entryToJoin(on: day.id))

        let saved = await store.addRecording(
            relativePath: audio.lastPathComponent, duration: 4, joining: entry.id, to: day.id, receipts: makeReceipts()
        )
        XCTAssertTrue(saved)
        let fetched = try await repository.fetchJournalDay(containing: start)
        let stored = try XCTUnwrap(fetched)
        XCTAssertEqual(stored.blocks.map(\.kind), [.text, .audio])
        XCTAssertEqual(JournalEntryGrouping.entries(for: stored.blocks).count, 1, "One entry, not two")
        XCTAssertEqual(stored.media.first?.relativePath, audio.lastPathComponent)
        XCTAssertTrue(exists(audio))
    }

    func testANewRecordingIsItsOwnEntry() async throws {
        let store = try await makeStore()
        await store.appendText("Before")
        let audio = try makeAudioFile()
        let saved = await store.addRecording(
            relativePath: audio.lastPathComponent, duration: 4, to: nil, receipts: makeReceipts()
        )
        XCTAssertTrue(saved)
        XCTAssertEqual(JournalEntryGrouping.entries(for: store.today?.blocks ?? []).count, 2)
    }

    func testTranscriptIsStoredOnce() async throws {
        let store = try await makeStore()
        let audio = try makeAudioFile()
        _ = await store.addRecording(
            relativePath: audio.lastPathComponent, duration: 4, to: nil, receipts: makeReceipts()
        )
        await store.updateAudioTranscription(relativePath: audio.lastPathComponent, text: "Three small words")

        let day = try XCTUnwrap(store.today)
        XCTAssertEqual(day.blocks.count, 1)
        XCTAssertEqual(day.displayText, "Three small words")
        XCTAssertEqual(store.insights.totalWords, 3)

        let block = try XCTUnwrap(day.blocks.first)
        XCTAssertTrue(JournalBlockTextEdit.isEditable(block))
        let edited = await store.updateBlockText(dayID: day.id, blockID: block.id, text: "Two words")
        XCTAssertTrue(edited)
        XCTAssertEqual(store.today?.displayText, "Two words")
        XCTAssertEqual(store.today?.audioRelativePaths, [audio.lastPathComponent])
        XCTAssertTrue(exists(audio))
    }

    func testUndoOfAddedMediaMovesItToRecentlyDeleted() async throws {
        let store = try await makeStore()
        let receipts = makeReceipts()
        await store.addPhotos([Data([1]), Data([2])], to: nil, receipts: receipts)
        let photos = try XCTUnwrap(receipts.latest(for: .journal))
        XCTAssertEqual(photos.message, "2 photos added")
        let photosOutcome = await store.undo(photos, receipts: receipts)
        XCTAssertEqual(photosOutcome, .undone)
        XCTAssertNil(store.today, "The day held nothing else")
        XCTAssertEqual(store.trash.items.count, 2)

        let audio = try makeAudioFile()
        _ = await store.addRecording(relativePath: audio.lastPathComponent, duration: 4, to: nil, receipts: receipts)
        let recording = try XCTUnwrap(receipts.latest(for: .journal))
        XCTAssertEqual(recording.message, "Recording saved")
        let outcome = await store.undo(recording, receipts: receipts)
        XCTAssertEqual(outcome, .undone)
        let item = try XCTUnwrap(store.trash.items.first)
        XCTAssertEqual(item.day.audioRelativePaths, [audio.lastPathComponent])
    }

    private func makeStore() async throws -> JournalStore {
        let store = try JournalTestStore.make(try await TrackTestRepository.make(), scratch: scratch)
        await store.load()
        return store
    }

    private func makeReceipts() -> DurableReceiptStore {
        DurableReceiptStore(directory: scratch.appendingPathComponent("Receipts", isDirectory: true))
    }

    private func makeAudioFile() throws -> URL {
        let url = try JournalAudioFiles.newRecordingURL()
        try Data("audio".utf8).write(to: url)
        createdFiles.append(url)
        return url
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
}
