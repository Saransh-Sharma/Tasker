import LifeBoardDomain
import XCTest
@testable import KnowledgeFeature
@testable import LifeBoard

@MainActor
final class FolioSidekickTests: XCTestCase {
    func testOfflineCastAndEveryMaterialHaveBundledArtwork() {
        let names = ["Eva", "Mist", "Finn", "Flint", "Friday", "Dash", "Muse", "Clip", "Pip",
                     "Scout", "Sato", "Reed", "Theo", "Sunny", "Sol", "Bean", "Fern", "Romy"]
        XCTAssertEqual(FolioSidekickIdentity.cast.map(\.name), names)
        XCTAssertEqual(Set(FolioSidekickIdentity.cast.map(\.id)).count, 18)
        XCTAssertNotNil(Bundle.main.url(forResource: "botijo", withExtension: "js"))
        XCTAssertNotNil(Bundle.main.url(forResource: "Botijo-LICENSE", withExtension: "txt"))
        for character in FolioSidekickIdentity.cast {
            var selection = FolioSidekickIdentity(character)
            for finish in FolioSidekickIdentity.finishes {
                selection.finish = finish
                XCTAssertNotNil(FolioSidekickThumbnail.image(for: selection))
            }
        }
    }

    func testPreviewCannotChangeConfirmedChoiceAndUnknownFinishRecoversInIsolation() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let sato = FolioSidekickIdentity.legacy(.sato)
        XCTAssertEqual(sato.name, "Sato")
        sato.confirm(in: defaults)
        var draft = FolioSidekickIdentity.legacy(.friday)
        draft.eyes = "big"
        draft.finish = "crochet"
        XCTAssertEqual(FolioSidekickIdentity.confirmed(in: defaults), sato)
        draft.confirm(in: defaults)
        XCTAssertEqual(FolioSidekickIdentity.confirmed(in: defaults), draft)
        let key = FolioSidekickIdentity.preference
        var saved = try XCTUnwrap(defaults.dictionary(forKey: key))
        saved["finish"] = "future"
        defaults.set(saved, forKey: key)
        let recovered = try XCTUnwrap(FolioSidekickIdentity.confirmed(in: defaults))
        XCTAssertEqual(recovered.finish, "gloss")
        XCTAssertEqual(recovered.eyes, "big")
        XCTAssertEqual(defaults.dictionary(forKey: key)?["finish"] as? String, "future")
        saved["version"] = 2
        defaults.set(saved, forKey: key)
        XCTAssertNil(FolioSidekickIdentity.confirmed(in: defaults))
    }

    func testTouchCentroidReturnsToRemainingPointAfterCancellation() {
        var points = SidekickTouchPoints()
        let a = NSObject(), b = NSObject()
        points.update(ObjectIdentifier(a), CGPoint(x: 60, y: 10))
        points.update(ObjectIdentifier(b), CGPoint(x: 120, y: 40))
        XCTAssertEqual(points.center, CGPoint(x: 90, y: 25))
        points.update(ObjectIdentifier(a), nil)
        XCTAssertEqual(points.center, CGPoint(x: 120, y: 40))
        points.update(ObjectIdentifier(b), nil)
        XCTAssertNil(points.center)
    }

    func testMoodInputKeepsAllFiveWordsWithoutGazeOrPraise() {
        XCTAssertEqual(FolioFeeling.allCases.map(\.pose), ["angry", "sad", "idle", "happy", "love"])
        for feeling in FolioFeeling.allCases {
            let pose = FolioSidekickPose(state: feeling.pose, badge: "success",
                                         reactions: .quiet, isMood: true, motion: true, gesture: "nod")
            XCTAssertEqual(FolioFeeling.read(feeling.promptID), feeling)
            XCTAssertEqual(pose.state, feeling.pose)
            XCTAssertFalse(pose.follows)
            XCTAssertNil(pose.gesture)
            XCTAssertEqual(pose.badge, "none")
        }
        XCTAssertNil(FolioFeeling.read(nil))
        XCTAssertEqual(JournalMood.dialOrder.count, 9)
    }

    func testQuietAndReducedMotionSuppressUnsolicitedGestures() {
        let quiet = FolioSidekickPose(state: "awake", badge: "success", reactions: .quiet, isMood: false, motion: true)
        XCTAssertEqual(quiet.state, "sleeping")
        XCTAssertEqual(quiet.badge, "none")
        let still = FolioSidekickPose(state: "error", badge: "error", reactions: .playful, isMood: false, motion: false)
        XCTAssertEqual(still.badge, "error")
        XCTAssertNil(still.gesture)
        XCTAssertFalse(still.follows)
    }

    func testLockedNoteDismissesOnlyAfterLatestSaveSucceeds() async {
        let writes = LockedNoteWrites()
        writes.edited()
        var attempts: [Int] = []
        let first = await writes.flush {
            attempts.append(writes.revision)
            if writes.revision == 1 { writes.edited() }
            else { throw CocoaError(.fileWriteOutOfSpace) }
        }
        XCTAssertFalse(first)
        XCTAssertTrue(writes.dirty)
        XCTAssertEqual(writes.saved, 1)
        let second = await writes.flush { attempts.append(writes.revision) }
        XCTAssertTrue(second)
        XCTAssertFalse(writes.dirty)
        _ = await writes.flush { XCTFail("A clean close must not write again") }
        XCTAssertEqual(attempts, [1, 2, 2])
    }

    func testLegacyJournalGrantCannotReachCloudEvenWhenUnlocked() {
        let selected = EvaDisclosure.grantsToConfirm([.journal, .health], isJournalLocked: false)
        XCTAssertEqual(selected, [.health])
        XCTAssertFalse(EvaDisclosure.choices.contains { $0.grant == .journal })
        let cached = EvaCloudContextSection(category: .journal, payload: .string("private"))
        let permitted = EvaTurnContextAssembler.permitted([cached], route: .chat, journalGate: .open)
        XCTAssertTrue(permitted.isEmpty)
        XCTAssertFalse(EvaContextRouteManifest.includes(.journal, route: .journalAnswer))
    }

    func testEvaStoppedRunCannotReplaceRetryAcrossThreads() {
        let original = EvaDeliveryAuthority(provider: "cloud", authenticated: true, revision: 1, grants: [.health])
        let updated = EvaDeliveryAuthority(provider: "cloud", authenticated: true, revision: 2, grants: [])
        let offline = EvaDeliveryAuthority(provider: "offline", authenticated: false, revision: nil, grants: [])
        let first = UUID(), retry = UUID(), thread = UUID()
        func mayDeliver(_ run: UUID, _ visible: UUID?, _ authority: EvaDeliveryAuthority) -> Bool {
            original.accepts(runID: run, threadID: thread, activeRun: retry, activeThread: thread,
                             visibleThread: visible, current: authority)
        }
        XCTAssertFalse(mayDeliver(first, thread, original))
        XCTAssertFalse(mayDeliver(retry, UUID(), original))
        XCTAssertFalse(mayDeliver(retry, nil, original))
        XCTAssertFalse(mayDeliver(retry, thread, updated))
        XCTAssertFalse(mayDeliver(retry, thread, offline))
        XCTAssertTrue(mayDeliver(retry, thread, original))
    }

    func testSearchRecentsIgnorePendingPrivateQueryAfterLock() async throws {
        let recents = try SearchTestSupport.recents()
        let task = SearchTestSupport.hit("Archive brief", .task)
        let journal = SearchTestSupport.hit("Private", .journal)
        final class Lock { var closed = false }
        let lock = Lock()
        let model = SearchModel(
            service: SearchService(sources: [
                StubSearchSource(kind: .journal, found: [journal]),
                StubSearchSource(kind: .task, found: [task])
            ]),
            store: recents, typingPause: .zero, isJournalLocked: { lock.closed }, unlock: { false }
        )
        model.update(text: "Private")
        model.submit()
        lock.closed = true
        model.journalAccessChanged()
        model.update(text: "brief")
        model.choose(.tasks)
        await model.running?.value
        XCTAssertEqual(model.results?.hits, [task])
        XCTAssertFalse(model.didOpen(journal))
        XCTAssertTrue(recents.load().isEmpty)
        XCTAssertTrue(model.didOpen(task))
        XCTAssertEqual(recents.load(), ["brief"])
    }

    func testJournalRetainsOriginalDayAndPhotoAcrossMidnight() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let repository = try await TrackTestRepository.make()
        let store = try JournalTestStore.make(repository, scratch: scratch)
        let receipts = DurableReceiptStore(directory: scratch.appendingPathComponent("Receipts"))
        let date = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: Date()))
        await store.saveDraftText("Before midnight", promptID: nil, editPosition: 12, for: date)
        await store.addPhotos([Data([1, 2, 3])], to: nil, date: date, receipts: receipts)
        XCTAssertEqual(store.draft?.editPosition, 12)
        let saved = await JournalPageWriter().save("At midnight", promptID: nil, to: store, receipts: receipts)
        XCTAssertTrue(saved)
        let previous = try await repository.fetchJournalDay(containing: date)
        XCTAssertEqual(previous?.blocks.map(\.kind), [.photo, .text])
        XCTAssertEqual(previous?.media.count, 1)
        XCTAssertNil(store.today)
        XCTAssertNil(store.draft)
    }

    func testJournalOlderSaveCannotClearANewerDraft() async throws {
        let repository = try await TrackTestRepository.make()
        let day = JournalDayValue(day: Date())
        let first = JournalDraftValue(dayID: day.id, day: day.day, text: "First")
        var next = first
        next.updatedAt = first.updatedAt.addingTimeInterval(2)
        next.text = "Second"
        try await repository.saveJournalDraft(next)
        try await repository.saveJournalText(day, clearing: first)
        let remaining = try await repository.fetchJournalDraft(dayID: day.id)
        XCTAssertEqual(remaining, next)
    }
    func testEvaScopeRevocationInvalidatesPreviewAndLegacyJournalGrant() {
        let current = EvaDeliveryAuthority(provider: "cloud", authenticated: true, revision: 8, grants: [.journal])
        let revoked = EvaDeliveryAuthority(provider: "cloud", authenticated: true, revision: 9, grants: [])
        let task = EvaSingleTaskQuestion.Source(id: UUID(), title: "Archive brief", updatedAt: Date())
        let another = EvaSingleTaskQuestion.Source(id: UUID(), title: "Draft update", updatedAt: Date())
        let edited = EvaSingleTaskQuestion.Source(id: task.id, title: "Revised brief", updatedAt: Date())
        let preview = EvaSingleTaskQuestion(source: task, question: "What next?", authority: current)
        XCTAssertTrue(preview.permits(current: current, available: [another, task]))
        XCTAssertFalse(preview.permits(current: revoked, available: [task]))
        XCTAssertFalse(preview.permits(current: current, available: [edited]))
        XCTAssertFalse(preview.permits(current: current, available: [another]))
        XCTAssertEqual(preview.prompt.messages.count, 1)
        XCTAssertEqual(preview.reviewedText, "Archive brief\n\nWhat next?")
        XCTAssertTrue(preview.prompt.cloudContext.isEmpty)
        XCTAssertNil(preview.prompt.userInstructions)
    }

    func testPreviewSeparatesNewDuplicateAndConflictDays() throws {
        let date = Date(timeIntervalSince1970: 1_777_000_000)
        let rows = (0..<16).map { JournalDayValue(day: date.addingTimeInterval(Double($0) * 86_400)) }
        var existing = Array(rows.prefix(4))
        existing[3].summary = "Preserve my edit"
        let archive = JournalBackupArchive(appVersion: "1", days: rows, reflectionReports: [])
        let preview = JournalStore.ImportPreview(archive: archive, existing: existing)
        XCTAssertEqual(preview.newDays.count, 12)
        XCTAssertEqual(preview.conflicts, [rows[3]])
        XCTAssertEqual(preview.duplicateCount, 3)
        let additional = try XCTUnwrap(preview.additionalDays.first)
        XCTAssertNotEqual(additional.id, existing[3].id)
        XCTAssertEqual(additional.day, existing[3].day)
        XCTAssertEqual(preview.additionalDays.first?.id, additional.id)
        XCTAssertEqual(existing[3].summary, "Preserve my edit")
    }

    func testStorageCheckLeavesOnlyTheOriginalRecords() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: directory) }
        for i in 1...17 {
            try Data([UInt8(i)]).write(to: directory.appendingPathComponent(String(i)))
        }
        try await StorageVerification.probe(directory: directory)
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: directory.path).count, 17)
        for i in 1...17 {
            XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(String(i))), Data([UInt8(i)]))
        }
    }
}
