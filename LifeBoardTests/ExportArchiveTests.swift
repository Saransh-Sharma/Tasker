import XCTest
@testable import LifeBoard

/// M37: "Export everything" holds everything, and only what it says.
final class ExportArchiveTests: XCTestCase {
    private static let withJournal = ExportOptions(includesJournal: true)

    private func text(of files: [String: Data]) -> String {
        files.values.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n")
    }

    /// A new record type must be exported, or left out on purpose.
    func testEveryStoredTypeIsExportedOrNamed() throws {
        let stored = Set(try PersistenceTestModel.model().entities.compactMap(\.name))
        let exported = Set(ExportKind.allCases.flatMap(\.sections).map(\.entityName))
        XCTAssertEqual(stored.subtracting(exported).subtracting(ExportKind.leftOut), [])
        XCTAssertEqual(exported.intersection(ExportKind.leftOut), [])
        XCTAssertEqual(exported.union(ExportKind.leftOut).subtracting(stored), [])
    }

    func testEveryKindArrivesWithTheSameCount() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        try await store.seedEveryKind()
        let archive = try await store.archiver().export(Self.withJournal)
        let files = try TestZip.files(in: archive.url)

        for kind in ExportKind.allCases where kind != .settings {
            XCTAssertEqual(archive.counts[kind], 2, kind.rawValue)
            for section in kind.sections {
                XCTAssertEqual(try TestZip.list(section.name, in: kind, from: files).count, 2, "\(kind) \(section.name)")
            }
        }
        XCTAssertEqual(try TestZip.list("settings", in: .settings, from: files).count, 1)

        let readme = String(decoding: try XCTUnwrap(files["README.txt"]), as: UTF8.self)
        for kind in ExportKind.allCases { XCTAssertTrue(readme.contains(kind.fileName), kind.fileName) }
        XCTAssertFalse(archive.leftOutJournal)
    }

    /// A template's tasks are in the projects file, never among the tasks.
    func testTemplateTasksGoWithTheirProject() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        let template = UUID()
        try await store.add("Project", id: template, ["templateID": template, "isArchived": true])
        try await store.add("TaskDefinition", ["title": "Pack", "projectID": template])
        try await store.add("TaskDefinition", ["title": "Call bank"])

        let archive = try await store.archiver().export(Self.withJournal)
        let files = try TestZip.files(in: archive.url)
        XCTAssertEqual(archive.counts[.tasks], 1)
        XCTAssertEqual(try TestZip.list("tasks", in: .tasks, from: files).map { $0["title"] as? String }, ["Call bank"])
        XCTAssertEqual(try TestZip.list("templateTasks", in: .projects, from: files).map { $0["title"] as? String }, ["Pack"])
    }

    /// Health records can sit in both stores while an old copy waits to go.
    func testARecordInBothStoresIsExportedOnce() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        let id = UUID()
        try await store.add("HydrationLog", id: id, ["amount": 250.0], in: "LocalOnly")
        try await store.add("HydrationLog", id: id, ["amount": 1.0], in: "CloudSync")
        let archive = try await store.archiver().export(Self.withJournal)
        let logs = try TestZip.list("logs", in: .water, from: TestZip.files(in: archive.url))
        XCTAssertEqual(logs.map { $0["amount"] as? Double }, [250])
    }

    // MARK: Sensitive trackers

    private func addSensitiveTracker(to store: DataControlTestStore) async throws {
        let id = try await store.add("TrackerDefinition", [
            "title": "Panic attacks", "unitLabel": "episodes", "privacyClassRaw": "sensitive", "isArchived": true,
            "choiceOptionsData": try JSONEncoder().encode(["At work"])
        ])
        try await store.add("TrackerEntry", [
            "trackerID": id, "numericValue": 3.0, "note": "After the panic at work",
            "valueData": try JSONEncoder().encode(TrackerValue.choice("At work"))
        ])
        try await store.add("RoutineStep", ["title": "panic attacks"])
        try await store.add("TrackerDefinition", ["title": "Reading", "privacyClassRaw": "standard"])
    }

    func testSensitiveNamesAreAbsentByDefault() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        try await addSensitiveTracker(to: store)
        let files = try TestZip.files(in: try await store.archiver().export(Self.withJournal).url)
        let all = text(of: files).lowercased()
        for word in ["panic", "episodes", "at work"] { XCTAssertFalse(all.contains(word), word) }

        let titles = try TestZip.list("definitions", in: .trackers, from: files).compactMap { $0["title"] as? String }
        XCTAssertEqual(Set(titles), ["Private tracker 1", "Reading"])
        let entry = try XCTUnwrap(TestZip.list("entries", in: .trackers, from: files).first)
        XCTAssertEqual(entry["numericValue"] as? Double, 3, "The entry itself stays")
    }

    func testSensitiveNamesArriveWhenAsked() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        try await addSensitiveTracker(to: store)
        let options = ExportOptions(includesJournal: true, includesSensitiveNames: true)
        let files = try TestZip.files(in: try await store.archiver().export(options).url)
        let titles = try TestZip.list("definitions", in: .trackers, from: files).compactMap { $0["title"] as? String }
        XCTAssertTrue(titles.contains("Panic attacks"), "An archived tracker is part of everything too")
    }

    // MARK: Journal

    func testALockedJournalIsLeftOutAndSaidSo() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        try await store.add("JournalBlock", ["text": "Only for me"])
        try await store.add("JournalMediaAttachment", ["payloadData": Data([0xFF, 0xD8, 1, 2])])
        let archive = try await store.archiver().export(ExportOptions(includesJournal: false))
        let files = try TestZip.files(in: archive.url)

        XCTAssertNil(files["journal.json"])
        XCTAssertFalse(files.keys.contains { $0.hasPrefix("media/journal") })
        XCTAssertFalse(text(of: files).contains("Only for me"))
        let readme = String(decoding: try XCTUnwrap(files["README.txt"]), as: UTF8.self)
        XCTAssertTrue(readme.contains("The journal. It was locked."))
        XCTAssertEqual(DataControlCopy.exported(leftOutJournal: archive.leftOutJournal), "Exported · journal left out")
    }

    func testRedactedJournalIncludesDatesWithoutTextOrFiles() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        try await store.add("JournalDay", ["summary": "Private heading"])
        try await store.add("JournalBlock", ["text": "Private entry"])
        try await store.add("JournalMediaAttachment", ["payloadData": Data([0xFF, 0xD8, 1, 2])])
        let archive = try await store.archiver().export(ExportOptions(includesJournal: true, redactsJournal: true))
        let files = try TestZip.files(in: archive.url)
        XCTAssertNotNil(files["journal.json"])
        XCTAssertFalse(files.keys.contains { $0.hasPrefix("media/journal") })
        XCTAssertFalse(text(of: files).contains("Private heading"))
        XCTAssertFalse(text(of: files).contains("Private entry"))
        XCTAssertEqual(archive.counts[.journal], 1)
    }

    func testPhotosAndRecordingsComeAlong() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        let photo = Data([0xFF, 0xD8, 1, 2])
        let sound = Data([9, 8, 7])
        try sound.write(to: store.recordings.appendingPathComponent("one.m4a"))
        let photoID = try await store.add("JournalMediaAttachment", ["payloadData": photo])
        let soundID = try await store.add("JournalMediaAttachment", ["relativePath": "one.m4a"])
        try await store.add("JournalMediaAttachment", ["relativePath": "elsewhere.m4a"])

        let files = try TestZip.files(in: try await store.archiver().export(Self.withJournal).url)
        XCTAssertEqual(files["media/journal/\(photoID.uuidString).jpg"], photo)
        XCTAssertEqual(files["media/journal/\(soundID.uuidString).m4a"], sound)
        let media = try TestZip.list("media", in: .journal, from: files)
        XCTAssertEqual(media.filter { $0["fileIsOnAnotherDevice"] as? Bool == true }.count, 1)
    }

    // MARK: Temporary files

    func testTheFileGoesAfterSharing() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        let archiver = store.archiver()
        let archive = try await archiver.export(Self.withJournal)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.url.path))
        archiver.discard(archive)
        XCTAssertTrue(store.workspaceIsEmpty)
    }

    func testNothingIsLeftAfterAFailure() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        // A date has no form in JSON, so the last file cannot be written.
        let archiver = store.archiver { [["key": "broken", "value": Date()]] }
        do {
            _ = try await archiver.export(Self.withJournal)
            XCTFail("Expected a failure")
        } catch {
            XCTAssertTrue(store.workspaceIsEmpty)
        }
        XCTAssertEqual(DataControlCopy.exportFailure, "Couldn’t export. Try again.")
    }

    func testNothingIsLeftAfterCancelling() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        let archiver = store.archiver()
        let options = ExportOptions(includesJournal: true)
        let export = _Concurrency.Task.detached { @Sendable () async throws -> ExportArchive in
            try await exportOnceCancelled(archiver, options)
        }
        export.cancel()
        let result = await export.result
        XCTAssertThrowsError(try result.get())
        XCTAssertTrue(store.workspaceIsEmpty)
    }

    func testSettingsNeverCarryASession() {
        let keys = ExportSettings.standardKeys + ExportSettings.sharedKeys
        for word in ["session", "installation", "token", "recovery", "personalMemory"] {
            XCTAssertFalse(keys.contains { $0.localizedCaseInsensitiveContains(word) }, word)
        }
    }
}

/// Starts exporting only once its task has been cancelled.
private func exportOnceCancelled(_ archiver: ExportArchiver, _ options: ExportOptions) async throws -> ExportArchive {
    while _Concurrency.Task.isCancelled == false { await _Concurrency.Task.yield() }
    return try await archiver.export(options)
}
