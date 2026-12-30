import CloudKit
@preconcurrency import CoreData
import LifeBoardContracts
import XCTest
@testable import LifeBoard

/// M37: everything goes, only when asked, and what stays is said. Every store
/// and folder here belongs to the test.
@MainActor
final class DeleteEverythingTests: XCTestCase {
    private func permit() throws -> DeletionPermit {
        try XCTUnwrap(DeletionConfirmation(openedAt: .distantPast).permit(at: Date(), needsAuthentication: false, isAuthenticated: false))
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Sweep-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: Stores

    func testNothingIsLeftAndTheNextLaunchFindsAFreshStore() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        try await store.seedEveryKind()
        // Big enough for Core Data to keep it in a file of its own.
        try await store.add("JournalMediaAttachment", ["payloadData": Data(repeating: 7, count: 400_000)])
        let before = try await DataControlTestStore.rows(in: store.container)
        XCTAssertGreaterThan(before.values.reduce(0, +), 100)

        try StoreFileEraser.erase(store.container, keepsSynced: false)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.group.path), [])

        let fresh = try await DataControlTestStore.open(store.root)
        defer { DataControlTestStore.close(fresh) }
        let after = try await DataControlTestStore.rows(in: fresh)
        XCTAssertEqual(after, [:])
    }

    /// Without iCloud's answer the synced file stays, with no records in it.
    func testAnUnfinishedICloudCopyKeepsOnlyItsDeletions() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        try await store.seedEveryKind()

        try await CloudCopyEraser.deleteSyncedRows(in: store.container)
        try StoreFileEraser.erase(store.container, keepsSynced: true)
        let names = try FileManager.default.contentsOfDirectory(atPath: store.group.path)
        XCTAssertTrue(names.contains(PersistentStoreLocationService.cloudStoreFileName))
        XCTAssertFalse(names.contains { $0.contains("TaskModelV3-local") })

        let again = try await DataControlTestStore.open(store.root)
        defer { DataControlTestStore.close(again) }
        let after = try await DataControlTestStore.rows(in: again)
        XCTAssertEqual(after, [:])
    }

    // MARK: Files and settings

    func testEverySideStoreIsRemoved() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let sideStores = DeviceFolders.ownedNames.union([
            AppGroupConstants.pendingCaptureInboxFileName, "FiledCaptures.json",
            AppGroupConstants.dayPlanWidgetFileName, AppGroupConstants.journalWidgetFileName,
            AppGroupConstants.habitWidgetUndoFileName, AppGroupConstants.taskListSnapshotFileName,
            AppGroupConstants.snapshotFileName, "SystemSurfaceSnapshots", "LifeBoardStoreQuarantine"
        ])
        for name in sideStores.union(["Library", ".com.apple.metadata"]) {
            let inside = folder.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: inside.appendingPathComponent("file"))
        }

        try DeviceFolders.sweep([SweepFolder(url: folder, keeps: ["Library"])])
        XCTAssertEqual(
            Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)), ["Library", ".com.apple.metadata"]
        )
    }

    /// A Mac app without a sandbox shares Application Support with every app.
    func testASharedFolderLosesOnlyOurFiles() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["LifeBoardJournalTrash", "SomeOtherApp"] {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try DeviceFolders.sweep([SweepFolder(url: folder, only: DeviceFolders.ownedNames)])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["SomeOtherApp"])
    }

    func testSettingsAreClearedByDomain() throws {
        let name = "DeleteEverythingTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.set(["bank"], forKey: SearchRecentsStore.key)
        PreferenceEraser.erase(domains: [name])
        XCTAssertNil(defaults.object(forKey: SearchRecentsStore.key))
    }

    // MARK: iCloud

    func testOfflineDeletesNothingHere() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        try await store.add("TaskDefinition")
        let eraser = CloudCopyEraser(container: store.container, zone: FakeZone(records: 1, isOffline: true), pause: {})
        do {
            try await eraser.erase()
            XCTFail("Expected an error")
        } catch {
            XCTAssertTrue(error is URLError)
        }
        let rows = try await DataControlTestStore.rows(in: store.container)
        XCTAssertEqual(rows["TaskDefinition"], 1)
    }

    /// Something this device never received has no row here to delete.
    func testWhatThisDeviceNeverReceivedIsDeletedToo() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        try await store.add("TaskDefinition")
        let zone = FakeZone(records: 3)
        try await CloudCopyEraser(container: store.container, zone: zone, looks: 4, looksBeforeDeleting: 1, pause: {}).erase()
        let left = try await zone.remaining()
        XCTAssertEqual(left.count, 0)
        let rows = try await DataControlTestStore.rows(in: store.container)
        XCTAssertNil(rows["TaskDefinition"])
    }

    func testItDoesNotSayDeletedWhileICloudStillHoldsRecords() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        let zone = FakeZone(records: 2, refuses: true)
        let eraser = CloudCopyEraser(container: store.container, zone: zone, looks: 3, looksBeforeDeleting: 1, pause: {})
        do {
            try await eraser.erase()
            XCTFail("Expected what is left")
        } catch let error as CloudCopyEraser.StillThere {
            XCTAssertEqual(error.left, 2)
        }
    }

    // MARK: The report

    func testAFailureMidwaySaysWhatWentAndWhatDidNot() async throws {
        let steps: [WipeStep] = [
            WipeStep(id: .chats) { _ in },
            WipeStep(id: .records) { _ in throw FilesLeft(left: 2) },
            WipeStep(id: .settings) { _ in }
        ]
        let report = await DataEraser.run(steps, permit: try permit())
        XCTAssertEqual(report.removed, [.chats, .settings])
        XCTAssertEqual(report.notRemoved, [.records])
        XCTAssertFalse(report.isComplete)
        XCTAssertEqual(DataControlCopy.outcome(of: .records, in: report), "2 left")
    }

    /// The account and iCloud come first, so that nothing here has gone yet.
    func testANetworkFailureStopsBeforeThisDevice() async throws {
        let steps: [WipeStep] = [
            WipeStep(id: .iCloud) { _ in throw URLError(.notConnectedToInternet) },
            WipeStep(id: .records) { _ in XCTFail("Nothing on the device may go") }
        ]
        let report = await DataEraser.run(steps, permit: try permit())
        XCTAssertEqual(report, WipeReport(removed: [], notRemoved: [.iCloud, .records]))
    }

    // MARK: Asking

    func testDeleteWaitsThreeSecondsAndForTheLock() {
        let opened = Date(timeIntervalSince1970: 1_000)
        let confirmation = DeletionConfirmation(openedAt: opened)
        XCTAssertEqual(confirmation.secondsLeft(at: opened), 3)
        XCTAssertNil(confirmation.permit(at: opened.addingTimeInterval(2.9), needsAuthentication: false, isAuthenticated: false))
        XCTAssertNil(confirmation.permit(at: opened.addingTimeInterval(3), needsAuthentication: true, isAuthenticated: false))
        XCTAssertNotNil(confirmation.permit(at: opened.addingTimeInterval(3), needsAuthentication: true, isAuthenticated: true))
        XCTAssertNotNil(confirmation.permit(at: opened.addingTimeInterval(3), needsAuthentication: false, isAuthenticated: false))
    }

    func testTheQuestionHasRealCounts() {
        let inventory = DataInventory(tasks: 412, notes: 38, entries: 120)
        XCTAssertEqual(DataControlCopy.question(inventory), "Delete 412 tasks, 38 notes and 120 entries?")
        XCTAssertEqual(
            DataControlCopy.consequence(.synced),
            "Removed from every device on this iCloud account. This can’t be undone."
        )
        XCTAssertEqual(DataControlCopy.consequence(.off), "This can’t be undone.")
        XCTAssertEqual(DataControlCopy.consequence(.unreachable), "This can’t be undone.")
        XCTAssertEqual(DataControlCopy.question(DataInventory(tasks: 1, notes: 0, entries: 2)), "Delete 1 task and 2 entries?")
        XCTAssertEqual(DataControlCopy.question(DataInventory()), "Delete everything?")
    }

    func testCountsComeFromTheStores() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        for entity in ["TaskDefinition", "KnowledgeNote", "JournalBlock", "TrackerEntry"] { try await store.add(entity) }
        let context = store.container.newBackgroundContext()
        let inventory = try await context.perform { try ExportRecordReader(context: context).inventory() }
        XCTAssertEqual(inventory, DataInventory(tasks: 1, notes: 1, entries: 2))
    }

    /// The whole screen, over steps that only record themselves.
    func testTheScreenAsksForTheLockThenRunsAndRestarts() async throws {
        let store = try await DataControlTestStore.make()
        defer { store.remove() }
        let ran = Recorder()
        let source = DataControlSource(
            archiver: store.archiver(),
            survey: { .init(inventory: DataInventory(tasks: 1), cloud: .synced, hasEvaAccount: false) },
            steps: { _ in
                [
                    WipeStep(id: .iCloud) { _ in throw URLError(.notConnectedToInternet) },
                    WipeStep(id: .records) { context in await ran.note(context.skipped) }
                ]
            }
        )
        let lock = FakeLock()
        let screen = ScreenLog()
        let model = DeleteEverythingModel(
            source: source, isJournalLockOn: { true }, authenticator: lock,
            clock: { screen.now }, restart: { screen.restarts.append($0) }
        )
        await model.load()
        let confirmation = model.openConfirmation()

        let early = await model.confirm(confirmation)
        XCTAssertFalse(early)
        XCTAssertEqual(lock.asked, 0, "Nobody is asked before the wait is over")

        screen.now = screen.now.addingTimeInterval(3)
        lock.opens = false
        let refused = await model.confirm(confirmation)
        XCTAssertFalse(refused)
        XCTAssertNotNil(model.notice)

        lock.opens = true
        let allowed = await model.confirm(confirmation)
        XCTAssertTrue(allowed)
        await model.run()
        XCTAssertEqual(model.phase, .stopped(WipeReport(removed: [], notRemoved: [.iCloud, .records])))
        XCTAssertTrue(model.canClose)
        XCTAssertEqual(screen.restarts, [])

        await model.deleteTheRest(without: .iCloud)
        let seen = await ran.skipped
        XCTAssertEqual(seen, [[.iCloud]])
        XCTAssertEqual(model.phase, .finished)
        XCTAssertEqual(screen.restarts, [true], "The synced store still has deletions to send")
    }

    /// Only this screen can delete: no route, intent, widget or notification.
    func testNothingElseCanStartIt() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let names = ["DataEraser", "DeletionPermit", "DeleteEverythingSheet", "LiveWipe", "StoreFileEraser", "FirstRunRestart"]
        var users: Set<String> = []
        for folder in ["LifeBoard", "LifeBoardWidgets", "LifeBoardShareExtension", "Shared", "Packages"] {
            let walker = FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil)
            for case let url as URL in try XCTUnwrap(walker) where url.pathExtension == "swift" {
                let source = try String(contentsOf: url, encoding: .utf8)
                if names.contains(where: { source.contains($0) }) { users.insert(url.lastPathComponent) }
            }
        }
        XCTAssertEqual(users, [
            "DeletePlan.swift", "DeleteEverythingModel.swift", "DeleteEverythingSheet.swift", "FirstRunRestart.swift",
            "DataControlSource.swift", "DeviceDataEraser.swift", "SettingsPrivacyPage.swift"
        ])
        XCTAssertFalse(SettingsRowCatalog.all.contains { $0.id == "settings.privacy.deleteEverything" && $0.opens != nil })
    }
}

private actor Recorder {
    private(set) var skipped: [Set<WipeStepID>] = []
    func note(_ value: Set<WipeStepID>) { skipped.append(value) }
}

@MainActor
private final class ScreenLog {
    var now = Date(timeIntervalSince1970: 1_000)
    var restarts: [Bool] = []
}

@MainActor
private final class FakeLock: JournalLockAuthenticating {
    var opens = true
    private(set) var asked = 0
    var canAuthenticate: Bool { true }

    func authenticate(reason: String) async throws {
        asked += 1
        if opens == false { throw CancellationError() }
    }
}

private actor FakeZone: CloudRecordZone {
    private var records: [CKRecord.ID]
    private let isOffline: Bool
    private let refuses: Bool

    init(records count: Int, isOffline: Bool = false, refuses: Bool = false) {
        records = (0..<count).map { CKRecord.ID(recordName: "record-\($0)") }
        self.isOffline = isOffline
        self.refuses = refuses
    }

    func remaining() throws -> [CKRecord.ID] {
        if isOffline { throw URLError(.notConnectedToInternet) }
        return records
    }

    func delete(_ gone: [CKRecord.ID]) {
        if refuses == false { records.removeAll(where: gone.contains) }
    }
}
