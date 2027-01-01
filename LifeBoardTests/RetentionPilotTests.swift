import Foundation
import Synchronization
import XCTest
@testable import LifeBoard

final class RetentionPilotTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let zone = TimeZone(secondsFromGMT: 0)!
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var file: URL { root.appendingPathComponent("local-v1.json") }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    private func session(day: Int = 0, enabled: Bool = true, allowed: Bool = true) -> RetentionPilot {
        let date = start.addingTimeInterval(TimeInterval(day * 86_400))
        return RetentionPilot(directory: root, enabled: enabled, consent: { allowed }, now: { date })
    }

    func testDisabledAndDeniedCannotRegisterOrWrite() {
        for pilot in [RetentionPilot(directory: root, consent: { true }), session(allowed: false)] {
            pilot.begin(eligible: true, build: "12", platform: .iPhone)
            XCTAssertNil(pilot.saved(.task))
            XCTAssertTrue(pilot.snapshot().isEmpty)
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        }
    }

    func testNoWriteBeforeStartAndNoCohortFromRestoredWorkspace() {
        let pilot = session()
        pilot.activity()
        XCTAssertNil(pilot.saved(.habit))
        pilot.begin(eligible: false, build: "12", platform: .mac)
        XCTAssertTrue(pilot.snapshot().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testColdRelaunchReplaysAndUndo() throws {
        let first = session()
        first.begin(eligible: true, build: "12", platform: .iPhone, zone: zone)
        first.activity()
        first.activity(checkpoint: true)
        XCTAssertEqual(first.snapshot().map(\.name), [.start])
        let original = try XCTUnwrap(first.saved(.task))
        let second = session(day: 1)
        second.begin(eligible: true, build: "13", platform: .iPad, zone: zone)
        XCTAssertEqual(first.snapshot(), second.snapshot())
        XCTAssertNil(second.saved(.task, token: original))
        let token = try XCTUnwrap(second.saved(.completion))
        XCTAssertTrue(second.snapshot().contains { $0.name == .usefulWeek })
        let reopened = session(day: 1)
        reopened.undo(token)
        XCTAssertEqual(reopened.snapshot(), first.snapshot())
        XCTAssertNil(reopened.saved(.completion, token: token))
        XCTAssertEqual(session(day: 2).snapshot(), first.snapshot())
        XCTAssertEqual(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testNoCategoryOrContentAndConsentRevocationDeletesFile() throws {
        let consent = MutexBox(true)
        let pilot = RetentionPilot(directory: root, enabled: true, consent: { consent.value })
        pilot.begin(eligible: true, build: "12", platform: .iPhone)
        for action in [RetentionPilot.Action.focus, .journal, .habit, .completion, .task] {
            XCTAssertNotNil(pilot.saved(action))
        }
        let body = try String(contentsOf: file, encoding: .utf8)
        for key in ["journal","taskID","habit","completion","focus","installationId","text","title"] {
            XCTAssertFalse(body.contains("\"\(key)\""), key)
        }
        consent.value = false
        XCTAssertNil(pilot.saved(.task))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        consent.value = true
        XCTAssertTrue(pilot.snapshot().isEmpty)
        XCTAssertNil(pilot.saved(.task))
    }

    func testWithdrawalAndExpiryAlsoEraseOnColdLaunch() throws {
        let first = session()
        first.begin(eligible: true, build: "12", platform: .iPhone, zone: zone)
        XCTAssertNotNil(first.saved(.task))
        XCTAssertFalse(session(day: 34).snapshot().isEmpty)
        XCTAssertTrue(session(day: 35).snapshot().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        let second = session()
        second.begin(eligible: true, build: "12", platform: .mac)
        XCTAssertNotNil(second.saved(.task))
        XCTAssertTrue(session(enabled: false).snapshot().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testUnavailableProtectedFileRetriesWithoutOverwritingTheCohort() throws {
        let first = session()
        first.begin(eligible: true, build: "12", platform: .iPhone, zone: zone)
        XCTAssertNotNil(first.saved(.task))
        let original = try Data(contentsOf: file)
        // A read error, distinct from malformed bytes or a missing file.
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let retry = session(day: 1)
        retry.begin(eligible: true, build: "13", platform: .mac, zone: zone)
        XCTAssertTrue(retry.snapshot().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        try FileManager.default.removeItem(at: file)
        try original.write(to: file)
        retry.activity()
        XCTAssertEqual(retry.snapshot(), first.snapshot())
        XCTAssertNotNil(retry.saved(.completion))
        XCTAssertTrue(retry.snapshot().contains { $0.name == .usefulWeek })
    }

    func testFailedCheckpointCanBeRetried() throws {
        let first = session()
        first.begin(eligible: true, build: "12", platform: .iPhone, zone: zone)
        let backup = root.appendingPathExtension("backup")
        try FileManager.default.moveItem(at: root, to: backup)
        defer { try? FileManager.default.removeItem(at: backup) }
        try Data().write(to: root)
        XCTAssertNotNil(first.saved(.task))
        try FileManager.default.removeItem(at: root)
        try FileManager.default.moveItem(at: backup, to: root)
        XCTAssertEqual(session().snapshot().map(\.name), [.start])
        first.activity(checkpoint: true)
        XCTAssertEqual(session().snapshot(), first.snapshot())
        XCTAssertTrue(first.snapshot().contains { $0.name == .activated })
    }

    func testMalformedStateCannotStartAReplacementCohort() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("invalid".utf8).write(to: file)
        let pilot = session()
        pilot.begin(eligible: true, build: "12", platform: .mac)
        XCTAssertTrue(pilot.snapshot().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}

private final class MutexBox: Sendable {
    private let storage: Mutex<Bool>
    init(_ initial: Bool) { storage = Mutex(initial) }
    var value: Bool {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}
