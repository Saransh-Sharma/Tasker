@preconcurrency import CoreData
import XCTest
@testable import LifeBoard

@MainActor
final class JournalDeleteUndoTests: XCTestCase {
    private var createdFiles: [URL] = []
    private var scratch: URL?

    override func tearDown() async throws {
        for url in createdFiles { try? FileManager.default.removeItem(at: url) }
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
        createdFiles = []
        scratch = nil
    }

    // M23: a deleted recording moves to Recently deleted at once, so it is no
    // longer in the live folder while its receipt is up, and stays in Recently
    // deleted after the receipt ends.

    func testUndoBringsBackTheDayAndItsAudio() async throws {
        let repository = try await makeRepository()
        let spotlight = RecordingJournalSpotlight()
        let store = try makeStore(repository, spotlight: spotlight)
        let audio = try makeAudioFile()
        let day = try await seedDay(audio: audio, in: repository)
        await store.load()
        let receipts = makeReceipts()

        await store.deleteDay(day, receipts: receipts)
        let whileDeleted = try await repository.fetchJournalDay(containing: day.day)
        XCTAssertNil(whileDeleted)
        XCTAssertFalse(exists(audio))
        let receipt = try XCTUnwrap(receipts.latest(for: .journal))
        XCTAssertEqual(receipt.message, "Day deleted")

        let outcome = await store.undo(receipt, receipts: receipts)
        XCTAssertEqual(outcome, .undone)
        try await waitForAudioSweep(store)
        let fetched = try await repository.fetchJournalDay(containing: day.day)
        let stored = try XCTUnwrap(fetched)
        XCTAssertEqual(stored.id, day.id)
        XCTAssertEqual(stored.blocks.map(\.id), day.blocks.map(\.id))
        XCTAssertEqual(stored.media.first?.relativePath, audio.lastPathComponent)
        XCTAssertTrue(exists(audio))
        XCTAssertTrue(store.trash.items.isEmpty)
        let cleanups = await spotlight.operations
        XCTAssertEqual(cleanups, [.remove(day.id), .clearLegacyDomain])
    }

    func testTheItemStaysWhenTheReceiptEnds() async throws {
        let repository = try await makeRepository()
        let store = try makeStore(repository)
        let audio = try makeAudioFile()
        let day = try await seedDay(audio: audio, in: repository)
        await store.load()
        let receipts = makeReceipts()
        await store.deleteDay(day, receipts: receipts)

        store.endDurableReceipt(in: receipts)
        try await waitForAudioSweep(store)
        let item = try XCTUnwrap(store.trash.items.first)
        let restored = await store.restore(item)
        XCTAssertTrue(restored)
        XCTAssertTrue(exists(audio))
    }

    func testUndoOfADeletedEntryKeepsWhatWasWrittenSince() async throws {
        let repository = try await makeRepository()
        let store = try makeStore(repository)
        let audio = try makeAudioFile()
        let day = try await seedDay(audio: audio, in: repository)
        await store.load()
        let recording = try XCTUnwrap(day.blocks.first(where: { $0.kind == .audio }))
        let receipts = makeReceipts()

        await store.deleteEntry(dayID: day.id, blockID: recording.id, receipts: receipts)
        let receipt = try XCTUnwrap(receipts.latest(for: .journal))
        XCTAssertEqual(receipt.message, "Entry deleted")
        await store.appendText("Written since")

        let outcome = await store.undo(receipt, receipts: receipts)
        XCTAssertEqual(outcome, .undone)
        let fetched = try await repository.fetchJournalDay(containing: day.day)
        let stored = try XCTUnwrap(fetched)
        XCTAssertEqual(stored.blocks.map(\.text), ["Before", nil, "Written since"])
        XCTAssertEqual(stored.media.first?.relativePath, audio.lastPathComponent)
        try await waitForAudioSweep(store)
        XCTAssertTrue(exists(audio))
    }

    func testUndoOfADeletedDayJoinsTheRecordWrittenSince() async throws {
        let repository = try await makeRepository()
        let store = try makeStore(repository)
        let audio = try makeAudioFile()
        let day = try await seedDay(audio: audio, in: repository)
        await store.load()

        let deleted = await store.trashDay(day)
        let item = try XCTUnwrap(deleted)
        await store.appendText("Written since")
        let restored = await store.restore(item)
        XCTAssertTrue(restored)

        let days = try await repository.fetchJournalDays(search: nil, starredOnly: false, mood: nil)
        XCTAssertEqual(days.count, 1, "A date keeps one record")
        XCTAssertEqual(days.first?.blocks.map(\.text), ["Before", nil, "Written since"])
        XCTAssertTrue(exists(audio))
    }

    func testFailedDeleteKeepsAudio() async throws {
        let base = try await makeRepository()
        let store = try makeStore(DeleteFailingRepository(base: base))
        let audio = try makeAudioFile()
        let day = try await seedDay(audio: audio, in: base)
        await store.load()
        let receipts = makeReceipts()

        await store.deleteDay(day, receipts: receipts)
        XCTAssertNil(receipts.latest(for: .journal))
        XCTAssertNotNil(store.errorMessage)
        XCTAssertNotNil(store.errorRetry)
        XCTAssertTrue(exists(audio))
        XCTAssertTrue(store.trash.items.isEmpty, "What is still in the journal is not in Recently deleted")
        let stored = try await base.fetchJournalDay(containing: day.day)
        XCTAssertEqual(stored?.id, day.id)
    }

    func testUndoOfSavedTextRestoresDraft() async throws {
        let repository = try await makeRepository()
        let store = try makeStore(repository)
        await store.load()
        await store.saveDraftText("A quiet morning", promptID: nil)
        let receipts = makeReceipts()

        let saved = await store.saveEntry("A quiet morning", promptID: nil, receipts: receipts)
        XCTAssertTrue(saved)
        let receipt = try XCTUnwrap(receipts.latest(for: .journal))
        XCTAssertEqual(receipt.message, "Entry saved")
        XCTAssertNil(store.draft)
        XCTAssertEqual(store.today?.blocks.map(\.text), ["A quiet morning"])

        let outcome = await store.undo(receipt, receipts: receipts)
        XCTAssertEqual(outcome, .undone)
        XCTAssertEqual(store.draft?.text, "A quiet morning")
        XCTAssertNil(store.today, "Undoing the day's first entry leaves no empty day")
        XCTAssertTrue(store.trash.items.isEmpty, "Words back in the draft are not deleted words")
    }

    func testJournalImportResumesWithStableConflictDecisions() async throws {
        let repository = try await makeRepository()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        scratch = root
        let recordings = root.appendingPathComponent("Recordings")
        let backups = root.appendingPathComponent("Backups")
        let source = try LocalJournalBackupService(rootURL: backups, audioRootURL: root, kdfIterations: 100)
        let samples = Data("recording".utf8)
        try samples.write(to: root.appendingPathComponent("source.m4a"))
        let date = Date(timeIntervalSince1970: 1_798_675_200)
        var days = (0..<16).map { JournalDayValue(day: date.addingTimeInterval(Double($0) * 86_400)) }
        for day in days.prefix(3) { try await repository.saveJournalDay(day) }
        var local = days[15]
        local.summary = "On this device"
        try await repository.saveJournalDay(local)
        days[15].summary = "From backup"
        let media = JournalMediaValue(dayID: local.id, kind: .audio, relativePath: "source.m4a",
                                      syncPolicy: .protectedLocalOnly)
        days[15].media = [media]
        days[15].blocks = [.init(dayID: local.id, kind: .audio, mediaID: media.id)]
        let file = try await source.createBackup(days: days, reflections: [], passphrase: "review fixture")
        func destination() throws -> LocalJournalBackupService {
            try LocalJournalBackupService(rootURL: backups, audioRootURL: recordings, kdfIterations: 100)
        }
        func open(_ service: LocalJournalBackupService) async throws -> JournalStore.ImportPreview {
            let review = try await service.inspectForReview(from: file.fileURL, passphrase: "review fixture")
            let existing = try await repository.fetchJournalDays(search: nil, starredOnly: false, mood: nil)
            return JournalStore.ImportPreview(archive: review.archive, existing: existing, resume: review.resume)
        }
        let first = try destination()
        var preview = try await open(first)
        XCTAssertEqual(preview.count, 12)
        XCTAssertEqual(preview.duplicateCount, 3)
        XCTAssertEqual(preview.conflicts.map(\.id), [local.id])
        preview.resume.keepBoth.insert(local.id)
        let copy = try XCTUnwrap(preview.additionalDays.first)
        let copyMedia = try XCTUnwrap(copy.media.first)
        // Simulate termination immediately after staging one protected clip.
        try await first.checkpoint(preview.resume)
        let name = try XCTUnwrap(preview.resume.audioNames[copyMedia.id]).uuidString + ".m4a"
        try samples.write(to: recordings.appendingPathComponent(name), options: [.atomic, .completeFileProtection])
        let restarted = try destination()
        let resumed = try await open(restarted)
        XCTAssertEqual(resumed.count, 13)
        XCTAssertEqual(resumed.additionalDays, [copy])
        let reports = try LocalWeeklyReflectionHistoryRepository(rootURL: root)
        let receipt = try await restarted.applyInspected(resumed.accepted, duplicatePolicy: .keepExisting,
            applyingTo: repository, reflectionRepository: reports, resume: resumed.resume)
        XCTAssertEqual(receipt.insertedDayIDs.count, 13)
        let replay = try await open(try destination())
        XCTAssertEqual(replay.count, 0)
        XCTAssertEqual(replay.duplicateCount, 16)
        let stored = try await repository.fetchJournalDays(search: nil, starredOnly: false, mood: nil)
        XCTAssertEqual(stored.first(where: { $0.id == local.id })?.summary, "On this device")
        XCTAssertEqual(stored.first(where: { $0.id == copy.id })?.media.first?.relativePath, name)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: recordings.path), [name])
    }

    func testJournalReviewKeepsOnlyTheChosenConflictAndClearsOnLock() async throws {
        let days = [JournalDayValue(day: Date(timeIntervalSince1970: 0)),
                    JournalDayValue(day: Date(timeIntervalSince1970: 86_400))]
        var local = days
        local[0].summary = "One"
        local[1].summary = "Two"
        let repository = try await makeRepository()
        for day in local { try await repository.saveJournalDay(day) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        scratch = root
        let service = try LocalJournalBackupService(rootURL: root, audioRootURL: root, kdfIterations: 100)
        let file = try await service.createBackup(days: days, reflections: [], passphrase: "review fixture")
        let store = JournalStore(repository: repository, derivedIndex: QuietJournalIndex(),
                                 spotlight: RecordingJournalSpotlight(),
                                 reflectionRepository: try LocalWeeklyReflectionHistoryRepository(rootURL: root),
                                 backupService: service)
        await store.inspectImport(fileURL: file.fileURL, passphrase: "review fixture")
        store.setKeepBoth(true, for: days[1].id)
        XCTAssertEqual(store.importPreview?.accepted.days.map(\.day), [days[1].day])
        store.setSearchAccess(false)
        XCTAssertNil(store.importPreview)
        await store.commitPreview()
        let stored = try await repository.fetchJournalDays(search: nil, starredOnly: false, mood: nil)
        XCTAssertEqual(Set(stored.map(\.id)), Set(local.map(\.id)))
    }

    func testJournalRestoreResumesAfterSaveBeforeTrashCleanup() async throws {
        let repository = try await makeRepository()
        let store = try makeStore(repository)
        let audio = try makeAudioFile()
        let original = try Data(contentsOf: audio)
        var day = try await seedDay(audio: audio, in: repository)
        day.blocks.append(.init(dayID: day.id, kind: .text, text: "Third", ordinal: 2))
        try await repository.saveJournalDay(day)
        await store.load()
        let deleted = await store.trashEntry(dayID: day.id, blockID: day.blocks[1].id)
        let item = try XCTUnwrap(deleted)
        await store.appendText("Fourth")
        let saved = try await repository.fetchJournalDay(containing: day.day)
        let combined = try XCTUnwrap(saved).joined(with: item.day, at: item.entryIndex)
        XCTAssertTrue(store.trash.returnRecordings(of: item))
        try await repository.saveJournalDay(combined)
        let reopened = try JournalTestStore.make(repository, scratch: XCTUnwrap(scratch))
        await reopened.load()
        let retried = await reopened.restore(item)
        let repeated = await reopened.restore(item)
        XCTAssertTrue(retried)
        XCTAssertFalse(repeated)
        XCTAssertTrue(reopened.trash.items.isEmpty)
        let current = try await repository.fetchJournalDay(containing: day.day)
        XCTAssertEqual(current?.blocks.map(\.text), ["Before", nil, "Third", "Fourth"])
        XCTAssertEqual(current?.updatedAt, combined.updatedAt)
        XCTAssertEqual(current?.media.map(\.id), day.media.map(\.id))
        XCTAssertEqual(try Data(contentsOf: audio), original)
    }

    // MARK: Fixtures

    private func seedDay(
        audio: URL,
        in repository: CoreDataLifeBoardPhaseIIRepository
    ) async throws -> JournalDayValue {
        var day = JournalDayValue(day: Calendar.current.startOfDay(for: Date()))
        let media = JournalMediaValue(
            dayID: day.id,
            kind: .audio,
            relativePath: audio.lastPathComponent,
            duration: 3,
            syncPolicy: .protectedLocalOnly
        )
        day.media = [media]
        day.blocks = [
            JournalBlockValue(dayID: day.id, kind: .text, text: "Before", ordinal: 0),
            JournalBlockValue(dayID: day.id, kind: .audio, mediaID: media.id, ordinal: 1)
        ]
        try await repository.saveJournalDay(day)
        return day
    }

    private func makeAudioFile() throws -> URL {
        let url = try JournalAudioFiles.newRecordingURL()
        try Data("audio".utf8).write(to: url)
        createdFiles.append(url)
        return url
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// `load()` sweeps orphaned recordings in a detached task. A second,
    /// unreferenced file disappearing proves the sweep has run.
    func testARecordingMadeAfterTheReadSurvivesTheSweep() async throws {
        let stale = try makeAudioFile()
        try await _Concurrency.Task.sleep(for: .milliseconds(20))
        let readAt = Date()
        try await _Concurrency.Task.sleep(for: .milliseconds(20))
        let fresh = try makeAudioFile()
        let others = Set(try FileManager.default.contentsOfDirectory(atPath: stale.deletingLastPathComponent().path))
            .subtracting([stale.lastPathComponent, fresh.lastPathComponent])

        try JournalAudioFiles.deleteOrphans(retaining: others, readAt: readAt)

        XCTAssertFalse(exists(stale), "Nothing refers to it and it predates the read")
        XCTAssertTrue(exists(fresh), "No day could hold it yet")
    }

    private func waitForAudioSweep(_ store: JournalStore) async throws {
        let orphan = try makeAudioFile()
        await store.load()
        for _ in 0..<100 where exists(orphan) { try await _Concurrency.Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(exists(orphan), "The orphan sweep should have run")
        // The sweep walks the folder in no particular order; let it finish.
        try await _Concurrency.Task.sleep(for: .milliseconds(100))
    }

    private func makeStore(
        _ repository: any PhaseIIRepository,
        spotlight: RecordingJournalSpotlight = RecordingJournalSpotlight()
    ) throws -> JournalStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("JournalDeleteUndoTests-\(UUID().uuidString)", isDirectory: true)
        scratch = root
        return try JournalTestStore.make(repository, scratch: root, spotlight: spotlight)
    }

    private func makeReceipts() -> DurableReceiptStore {
        DurableReceiptStore(directory: scratch?.appendingPathComponent("Receipts", isDirectory: true))
    }

    private func makeRepository() async throws -> CoreDataLifeBoardPhaseIIRepository {
        let model = try XCTUnwrap(NSManagedObjectModel(
            contentsOf: try PersistenceTestModel.url().appendingPathComponent("TaskModelV3_BehaviorFlagship.mom")
        ))
        let container = NSPersistentContainer(name: "JournalDeleteUndo-\(UUID().uuidString)", managedObjectModel: model)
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

/// Delegates everything except deleting a day, which always fails.
private struct DeleteFailingRepository: PhaseIIRepository {
    let base: CoreDataLifeBoardPhaseIIRepository
    func fetchTrackers() async throws -> [TrackerDefinitionValue] { try await base.fetchTrackers() }
    func saveTracker(_ value: TrackerDefinitionValue) async throws { try await base.saveTracker(value) }
    func deleteTracker(id: UUID) async throws { try await base.deleteTracker(id: id) }
    func fetchTrackerEntries(trackerID: UUID?) async throws -> [TrackerEntryValue] { try await base.fetchTrackerEntries(trackerID: trackerID) }
    func fetchTrackerEntries(trackerID: UUID?, from: Date, to: Date) async throws -> [TrackerEntryValue] { try await base.fetchTrackerEntries(trackerID: trackerID, from: from, to: to) }
    func fetchJournalDays(from: Date, to: Date) async throws -> [JournalDayValue] { try await base.fetchJournalDays(from: from, to: to) }
    func fetchJournalEvidence(from: Date, to: Date) async throws -> [JournalEvidenceSummary] { try await base.fetchJournalEvidence(from: from, to: to) }
    func saveTrackerEntry(_ value: TrackerEntryValue) async throws { try await base.saveTrackerEntry(value) }
    func deleteTrackerEntry(id: UUID) async throws { try await base.deleteTrackerEntry(id: id) }
    func fetchMoodCheckIns(from: Date?, to: Date?) async throws -> [MoodEnergyCheckInValue] { try await base.fetchMoodCheckIns(from: from, to: to) }
    func saveMoodCheckIn(_ value: MoodEnergyCheckInValue) async throws { try await base.saveMoodCheckIn(value) }
    func deleteMoodCheckIn(id: UUID) async throws { try await base.deleteMoodCheckIn(id: id) }
    func fetchMedications() async throws -> [MedicationDefinitionValue] { try await base.fetchMedications() }
    func saveMedication(_ value: MedicationDefinitionValue) async throws { try await base.saveMedication(value) }
    func deleteMedication(id: UUID) async throws { try await base.deleteMedication(id: id) }
    func fetchMedicationSchedules(medicationID: UUID?) async throws -> [MedicationScheduleValue] { try await base.fetchMedicationSchedules(medicationID: medicationID) }
    func saveMedicationSchedule(_ value: MedicationScheduleValue) async throws { try await base.saveMedicationSchedule(value) }
    func fetchMedicationEvents(from: Date, to: Date) async throws -> [MedicationEventValue] { try await base.fetchMedicationEvents(from: from, to: to) }
    func saveMedicationEvent(_ value: MedicationEventValue) async throws { try await base.saveMedicationEvent(value) }
    func fetchFastingSessions(limit: Int) async throws -> [FastingSessionValue] { try await base.fetchFastingSessions(limit: limit) }
    func saveFastingSession(_ value: FastingSessionValue) async throws { try await base.saveFastingSession(value) }
    func fetchFastingTemplates(includeArchived: Bool) async throws -> [FastingTemplateValue] { try await base.fetchFastingTemplates(includeArchived: includeArchived) }
    func saveFastingTemplate(_ value: FastingTemplateValue) async throws { try await base.saveFastingTemplate(value) }
    func fetchJournalDays(search: String?, starredOnly: Bool, mood: JournalMood?) async throws -> [JournalDayValue] { try await base.fetchJournalDays(search: search, starredOnly: starredOnly, mood: mood) }
    func fetchJournalDay(containing date: Date) async throws -> JournalDayValue? { try await base.fetchJournalDay(containing: date) }
    func saveJournalDay(_ value: JournalDayValue) async throws { try await base.saveJournalDay(value) }
    func deleteJournalDay(id: UUID) async throws { throw CocoaError(.fileWriteUnknown) }
    func fetchJournalDraft(dayID: UUID?) async throws -> JournalDraftValue? { try await base.fetchJournalDraft(dayID: dayID) }
    func saveJournalDraft(_ value: JournalDraftValue) async throws { try await base.saveJournalDraft(value) }
    func deleteJournalDraft(id: UUID) async throws { try await base.deleteJournalDraft(id: id) }
    func fetchKnowledgeSpaces() async throws -> [KnowledgeSpaceValue] { try await base.fetchKnowledgeSpaces() }
    func saveKnowledgeSpace(_ value: KnowledgeSpaceValue) async throws { try await base.saveKnowledgeSpace(value) }
    func fetchKnowledgeFolders(spaceID: UUID?) async throws -> [KnowledgeFolderValue] { try await base.fetchKnowledgeFolders(spaceID: spaceID) }
    func saveKnowledgeFolder(_ value: KnowledgeFolderValue) async throws { try await base.saveKnowledgeFolder(value) }
    func fetchKnowledgeNotes(search: String?, spaceID: UUID?) async throws -> [KnowledgeNoteValue] { try await base.fetchKnowledgeNotes(search: search, spaceID: spaceID) }
    func saveKnowledgeNote(_ value: KnowledgeNoteValue) async throws { try await base.saveKnowledgeNote(value) }
    func deleteKnowledgeNote(id: UUID) async throws { try await base.deleteKnowledgeNote(id: id) }
    func fetchKnowledgeTags() async throws -> [KnowledgeTagValue] { try await base.fetchKnowledgeTags() }
    func saveKnowledgeTag(_ value: KnowledgeTagValue) async throws { try await base.saveKnowledgeTag(value) }
    func fetchKnowledgeLinks() async throws -> [KnowledgeLinkValue] { try await base.fetchKnowledgeLinks() }
    func saveKnowledgeLink(_ value: KnowledgeLinkValue) async throws { try await base.saveKnowledgeLink(value) }
    func deleteKnowledgeLink(id: UUID) async throws { try await base.deleteKnowledgeLink(id: id) }
    func fetchKnowledgeAttachments(noteID: UUID) async throws -> [KnowledgeAttachmentValue] { try await base.fetchKnowledgeAttachments(noteID: noteID) }
    func saveKnowledgeAttachment(_ value: KnowledgeAttachmentValue) async throws { try await base.saveKnowledgeAttachment(value) }
    func deleteKnowledgeAttachment(id: UUID) async throws { try await base.deleteKnowledgeAttachment(id: id) }
    func fetchKnowledgeNotes(query: KnowledgeNoteQuery) async throws -> [KnowledgeNoteValue] { try await base.fetchKnowledgeNotes(query: query) }
    func fetchKnowledgeSmartCollections(spaceID: UUID?) async throws -> [KnowledgeSmartCollectionValue] { try await base.fetchKnowledgeSmartCollections(spaceID: spaceID) }
    func saveKnowledgeSmartCollection(_ value: KnowledgeSmartCollectionValue) async throws { try await base.saveKnowledgeSmartCollection(value) }
    func deleteKnowledgeSmartCollection(id: UUID) async throws { try await base.deleteKnowledgeSmartCollection(id: id) }
    func fetchKnowledgeDraft(noteID: UUID) async throws -> KnowledgeNoteDraftValue? { try await base.fetchKnowledgeDraft(noteID: noteID) }
    func saveKnowledgeDraft(_ value: KnowledgeNoteDraftValue) async throws { try await base.saveKnowledgeDraft(value) }
    func deleteKnowledgeDraft(noteID: UUID) async throws { try await base.deleteKnowledgeDraft(noteID: noteID) }
    func fetchKnowledgeRevisions(noteID: UUID) async throws -> [KnowledgeNoteRevisionValue] { try await base.fetchKnowledgeRevisions(noteID: noteID) }
    func saveKnowledgeRevision(_ value: KnowledgeNoteRevisionValue) async throws { try await base.saveKnowledgeRevision(value) }
    func pruneKnowledgeRecovery(now: Date) async throws { try await base.pruneKnowledgeRecovery(now: now) }
}
