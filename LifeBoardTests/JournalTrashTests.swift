import XCTest
@testable import LifeBoard

@MainActor
final class JournalTrashTests: XCTestCase {
    private var scratch = URL(fileURLWithPath: "/")
    private var createdFiles: [URL] = []
    private var now = Date()

    override func setUp() async throws {
        now = Date()
        scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("JournalTrashTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: scratch)
        for url in createdFiles { try? FileManager.default.removeItem(at: url) }
        createdFiles = []
    }

    func testJournalSearchRejectsFallbackAfterAccessLoss() async throws {
        let repository = try await TrackTestRepository.make()
        let index = DelayedSearchIndex()
        let store = try JournalTestStore.make(repository, scratch: scratch, index: index)
        for offset in 0..<10 {
            let day = JournalDayValue(day: Date(timeIntervalSince1970: 1_796_000_000 + Double(offset * 86_400)),
                                      summary: "Private match")
            try await repository.saveJournalDay(day)
        }
        await store.load()
        XCTAssertEqual(store.days.count, 10)
        store.searchText = "Private"
        let pending = _Concurrency.Task { await store.search() }
        await index.waitForSearch()
        store.setSearchAccess(false)
        await index.finish()
        await pending.value
        XCTAssertEqual(store.searchState, .idle)
        XCTAssertTrue(store.days.isEmpty)
        XCTAssertTrue(store.searchText.isEmpty)
        store.setSearchAccess(true)
        XCTAssertEqual(store.days.count, 10)
    }

    func testDeletedDayRestoresAndLeavesSearch() async throws {
        let repository = try await TrackTestRepository.make()
        let index = RecordingJournalIndex()
        let store = try JournalTestStore.make(repository, scratch: scratch, index: index)
        let day = try await seed(["The lease is done"], photo: Data([1, 2, 3]), in: repository)
        await store.load()

        let deleted = await store.trashDay(day)
        let item = try XCTUnwrap(deleted)

        // Every reader (search, widgets, Eva, On this day) goes through these.
        let days = try await repository.fetchJournalDays(search: nil, starredOnly: false, mood: nil)
        XCTAssertTrue(days.isEmpty)
        let found = try await repository.fetchJournalDays(search: "lease", starredOnly: false, mood: nil)
        XCTAssertTrue(found.isEmpty)
        XCTAssertTrue(store.allDays.isEmpty)
        let removed = await index.removed
        XCTAssertEqual(removed, [day.id], "The derived index forgets the day at once")

        let restored = await store.restore(item)
        XCTAssertTrue(restored)
        let back = try await repository.fetchJournalDay(containing: day.day)
        XCTAssertEqual(back?.id, day.id)
        XCTAssertEqual(back?.blocks.map(\.id), day.blocks.map(\.id))
        XCTAssertEqual(back?.media.first?.payload, Data([1, 2, 3]), "The photo came back from its file")
        XCTAssertTrue(store.trash.items.isEmpty)
    }

    func testADeletedEntryLeavesTheIndexedText() async throws {
        let repository = try await TrackTestRepository.make()
        let index = RecordingJournalIndex()
        let store = try JournalTestStore.make(repository, scratch: scratch, index: index)
        let day = try await seed(["Keep", "Forget"], in: repository)
        await store.load()

        let deleted = await store.trashEntry(dayID: day.id, blockID: day.blocks[1].id)
        let item = try XCTUnwrap(deleted)
        XCTAssertTrue(item.isEntry)
        let texts = await index.lastText
        XCTAssertEqual(texts?.contains("Forget"), false)
        XCTAssertEqual(texts?.contains("Keep"), true)
    }

    func testAudioTravelsWithTheTrashedDay() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try JournalTestStore.make(repository, scratch: scratch)
        let audio = try makeAudioFile()
        let day = try await seed(["Before"], audio: audio, in: repository)
        await store.load()

        let deleted = await store.trashDay(day)
        let item = try XCTUnwrap(deleted)
        let kept = trashFolder(item).appendingPathComponent(audio.lastPathComponent)
        XCTAssertFalse(exists(audio), "Moved, not copied")
        XCTAssertTrue(exists(kept))

        // Relaunched: the list comes from disk and the recording comes back.
        let relaunched = try JournalTestStore.make(repository, scratch: scratch)
        await relaunched.load()
        relaunched.settleTrash()
        let found = try XCTUnwrap(relaunched.trash.items.first)
        XCTAssertEqual(found, item)
        let restored = await relaunched.restore(found)
        XCTAssertTrue(restored)
        XCTAssertTrue(exists(audio))
        XCTAssertFalse(exists(trashFolder(item)))
        XCTAssertEqual(relaunched.today?.audioRelativePaths, [audio.lastPathComponent])
    }

    func testItemsOlderThanThirtyDaysArePurged() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try JournalTestStore.make(repository, scratch: scratch, clock: { self.now })
        let audio = try makeAudioFile()
        let day = try await seed(["Old"], audio: audio, in: repository)
        await store.load()
        let deleted = await store.trashDay(day)
        let item = try XCTUnwrap(deleted)

        now += 29 * 86_400
        store.trash.purgeExpired()
        XCTAssertEqual(store.trash.items.map(\.id), [item.id])
        XCTAssertEqual(item.daysLeft(at: now), 1)

        now += 86_400
        store.trash.purgeExpired()
        XCTAssertTrue(store.trash.items.isEmpty)
        XCTAssertFalse(exists(trashFolder(item)), "The words and the recording are gone from disk")
        XCTAssertFalse(exists(audio))
    }

    func testRestoreKeepsNewerEdits() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try JournalTestStore.make(repository, scratch: scratch)
        let day = try await seed(["First", "Second"], in: repository)
        await store.load()

        // The same day comes back with a newer edit, as a sync would bring it.
        let deleted = await store.trashDay(day)
        let item = try XCTUnwrap(deleted)
        var newer = day
        newer.summary = "Named since"
        newer.blocks = [day.blocks[0]]
        newer.blocks[0].text = "First, corrected"
        try await repository.saveJournalDay(newer)
        await store.load()
        await store.appendText("Written since")

        let restored = await store.restore(item)
        XCTAssertTrue(restored)
        let fetched = try await repository.fetchJournalDay(containing: day.day)
        let stored = try XCTUnwrap(fetched)
        XCTAssertEqual(stored.summary, "Named since")
        XCTAssertEqual(Set(stored.blocks.compactMap(\.text)), ["First, corrected", "Second", "Written since"])
        XCTAssertEqual(stored.blocks.count, 3)
        XCTAssertEqual(stored.blocks.map(\.ordinal), [0, 1, 2])
    }

    func testAnEntryRestoresAfterItsDayIsDeletedToo() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try JournalTestStore.make(repository, scratch: scratch)
        let day = try await seed(["One", "Two"], in: repository)
        await store.load()

        let entry = await store.trashEntry(dayID: day.id, blockID: day.blocks[1].id)
        let entryItem = try XCTUnwrap(entry)
        let latest = try XCTUnwrap(store.today)
        let whole = await store.trashDay(latest)
        let dayItem = try XCTUnwrap(whole)

        let first = await store.restore(entryItem)
        XCTAssertTrue(first)
        XCTAssertEqual(store.today?.blocks.map(\.text), ["Two"])
        let second = await store.restore(dayItem)
        XCTAssertTrue(second)
        XCTAssertEqual(store.today?.blocks.map(\.text), ["One", "Two"])
        XCTAssertTrue(store.trash.items.isEmpty)
    }

    func testALockedJournalShowsAndRestoresNothing() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try JournalTestStore.make(repository, scratch: scratch)
        let day = try await seed(["Private"], in: repository)
        await store.load()
        let deleted = await store.trashDay(day)
        let item = try XCTUnwrap(deleted)

        // Closed until the journal on screen says otherwise.
        XCTAssertTrue(store.trash.listedItems.isEmpty, "No count and no list")
        store.trash.requestList()
        XCTAssertEqual(store.trash.listRequestID, 0, "The list does not open")
        let refused = await store.restoreFromList(item)
        XCTAssertFalse(refused)
        let stillGone = try await repository.fetchJournalDay(containing: day.day)
        XCTAssertNil(stillGone)

        store.trash.isUnlocked = true
        XCTAssertEqual(store.trash.listedItems, [item])
        store.trash.requestList()
        XCTAssertEqual(store.trash.listRequestID, 1)

        store.trash.isUnlocked = false
        XCTAssertTrue(store.trash.listedItems.isEmpty, "Locking again hides it")
        store.trash.isUnlocked = true
        let restored = await store.restoreFromList(item)
        XCTAssertTrue(restored)
    }

    /// Widgets, Eva evidence, summaries and Insights read these; Spotlight
    /// holds no journal day at all.
    func testTrashedTextReachesNoReader() async throws {
        let marker = "PRIVATEMARKER"
        let repository = try await TrackTestRepository.make()
        let index = RecordingJournalIndex()
        let store = try JournalTestStore.make(repository, scratch: scratch, index: index)
        let day = try await seed(["Keep", marker], in: repository)
        await store.load()
        let from = day.day.addingTimeInterval(-86_400)
        let to = day.day.addingTimeInterval(2 * 86_400)

        _ = await store.trashEntry(dayID: day.id, blockID: day.blocks[1].id)
        let indexed = await index.lastText
        XCTAssertEqual(indexed?.contains(marker), false)
        let snapshots = try await repository.fetchJournalDays(from: from, to: to).map(JournalEntrySnapshot.init(day:))
        XCTAssertEqual(snapshots.count, 1)
        XCTAssertFalse(snapshots.contains { $0.text.contains(marker) })

        let rest = try XCTUnwrap(store.today)
        _ = await store.trashDay(rest)
        let evidence = try await repository.fetchJournalEvidence(from: from, to: to)
        XCTAssertTrue(evidence.isEmpty)
        let found = try await repository.fetchJournalDays(search: marker, starredOnly: false, mood: nil)
        XCTAssertTrue(found.isEmpty)
        XCTAssertTrue(store.days.isEmpty)
        XCTAssertEqual(store.insights.totalWords, 0)
        XCTAssertEqual(store.trash.items.count, 2)
    }

    func testAnAppResetLeavesNoFiles() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try JournalTestStore.make(repository, scratch: scratch)
        let day = try await seed(["Gone"], in: repository)
        await store.load()
        _ = await store.trashDay(day)
        store.dayDrafts.save("Draft", for: day.day)

        store.trash.erase()
        store.dayDrafts.eraseAll()
        XCTAssertTrue(store.trash.items.isEmpty)
        XCTAssertFalse(exists(scratch.appendingPathComponent("Trash", isDirectory: true)))
        XCTAssertEqual(store.dayDrafts.text(for: day.day), "")
    }

    func testWordsKeptFromEvaStayKept() {
        var removed = JournalDayValue(day: now)
        removed.aiExclusion = .excludedFromAI
        let current = JournalDayValue(day: now)
        XCTAssertEqual(current.joined(with: removed).aiExclusion, .excludedFromAI)
    }

    // MARK: Fixtures

    private func seed(
        _ texts: [String], photo: Data? = nil, audio: URL? = nil, in repository: CoreDataLifeBoardPhaseIIRepository
    ) async throws -> JournalDayValue {
        var day = JournalDayValue(day: Calendar.current.startOfDay(for: Date()))
        day.blocks = texts.enumerated().map {
            JournalBlockValue(dayID: day.id, kind: .text, text: $0.element, ordinal: $0.offset)
        }
        if let photo {
            let media = JournalMediaValue(dayID: day.id, kind: .photo, payload: photo, syncPolicy: .privateCloud)
            day.media.append(media)
            day.blocks.append(.init(dayID: day.id, kind: .photo, mediaID: media.id, ordinal: day.blocks.count))
        }
        if let audio {
            let media = JournalMediaValue(
                dayID: day.id, kind: .audio, relativePath: audio.lastPathComponent, duration: 3,
                syncPolicy: .protectedLocalOnly
            )
            day.media.append(media)
            day.blocks.append(.init(dayID: day.id, kind: .audio, mediaID: media.id, ordinal: day.blocks.count))
        }
        try await repository.saveJournalDay(day)
        return day
    }

    private func makeAudioFile() throws -> URL {
        let url = try JournalAudioFiles.newRecordingURL()
        try Data("audio".utf8).write(to: url)
        createdFiles.append(url)
        return url
    }

    private func trashFolder(_ item: JournalTrashItem) -> URL {
        scratch.appendingPathComponent("Trash", isDirectory: true)
            .appendingPathComponent(item.id.uuidString, isDirectory: true)
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
}

private actor RecordingJournalIndex: JournalDerivedIndexRepository {
    private(set) var removed: [UUID] = []
    private(set) var lastText: String?

    func rebuild(entries: [JournalEntrySnapshot]) async throws {}
    func upsert(entry: JournalEntrySnapshot) async throws { lastText = entry.text }
    func remove(entryID: UUID) async throws { removed.append(entryID) }
    func search(query: String, limit: Int) async throws -> [JournalEvidenceReference] { [] }
    func invalidate() async throws {}
}


private actor DelayedSearchIndex: JournalDerivedIndexRepository {
    private var started: CheckedContinuation<Void, Never>?
    private var pending: CheckedContinuation<Void, Never>?
    func rebuild(entries: [JournalEntrySnapshot]) async throws {}
    func upsert(entry: JournalEntrySnapshot) async throws {}
    func remove(entryID: UUID) async throws {}
    func invalidate() async throws {}
    func waitForSearch() async {
        if pending == nil { await withCheckedContinuation { started = $0 } }
    }
    func finish() {
        pending?.resume()
        pending = nil
    }
    func search(query: String, limit: Int) async throws -> [JournalEvidenceReference] {
        await withCheckedContinuation { pending = $0; started?.resume(); started = nil }
        throw CocoaError(.fileReadUnknown)
    }
}
