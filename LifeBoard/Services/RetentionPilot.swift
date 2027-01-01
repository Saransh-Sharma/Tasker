import Foundation
import Synchronization
import UIKit

/// Local engineering pilot. Never enqueue this state in ProductTelemetry.
/// Only the Debug scheme can opt into the pilot, on a clean, unseeded install.
final class RetentionPilot: Sendable {
    enum Action { case setupCapture, task, completion, journal, focus, habit }

    static let shared: RetentionPilot = {
        #if DEBUG
        let process = ProcessInfo.processInfo
        let enabled = process.environment["LIFEBOARD_LOCAL_RETENTION_PILOT"] == "1"
            && process.environment["XCTestConfigurationFilePath"] == nil
            && !process.arguments.contains {
                $0 == "-UI_TESTING" || $0 == "-SKIP_ONBOARDING" || $0.hasPrefix("-LIFEBOARD_TEST_")
            }
        #else
        let enabled = false
        #endif
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return RetentionPilot(directory: root?.appendingPathComponent("LifeBoard", isDirectory: true).appendingPathComponent("LocalRetention", isDirectory: true),
                              enabled: enabled, consent: {
            ProductTelemetry.isEnabled && AppRuntimeConfigurationStore.current.productEventsEnabled
        })
    }()

    private struct State {
        var ledger: RetentionMilestones?
        var closed = false
        var needsLoad = true
    }

    #if DEBUG
    var showLocalDiagnostics: Bool { enabled }
    #endif

    private let state = Mutex(State())
    private let enabled: Bool
    private let consent: @Sendable () -> Bool
    private let file: URL?
    private let now: @Sendable () -> Date

    init(directory: URL?, enabled: Bool = false,
         consent: @escaping @Sendable () -> Bool,
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.enabled = enabled
        self.consent = consent
        self.now = now
        file = directory?.appendingPathComponent("local-v1.json")
        state.withLock { loadIfNeeded(&$0) }
    }

    /// A background intent can run while protected files are locked. Never
    /// treat a transient read failure as an empty, expired or corrupt ledger.
    private func loadIfNeeded(_ s: inout State) {
        guard s.needsLoad, !s.closed, let file else { return }
        guard enabled, consent() else { clear(&s); return }
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            s.needsLoad = false
            return
        } catch {
            return
        }
        guard let ledger = try? JSONDecoder().decode(RetentionMilestones.self, from: data),
              !ledger.isExpired(at: now()) else {
            clear(&s)
            return
        }
        s.ledger = ledger
        s.needsLoad = false
    }

    @MainActor
    func startFreshSetup() {
        // A first import can arrive after the onboarding grace period.
        // Exclude that uncertain start rather than classifying a restore as new.
        guard enabled, !CloudSyncStatusStore.shared.mightStillReceiveFirstImport else { return }
        #if targetEnvironment(macCatalyst)
        let platform = RetentionMilestones.Platform.mac
        #else
        let platform: RetentionMilestones.Platform = UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
        #endif
        begin(eligible: true, build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
              platform: platform)
    }

    /// Called only on the automatic first setup path, after the existing
    /// workspace and first cloud-import checks. A resume never resets the clock.
    func begin(eligible: Bool, build: String, platform: RetentionMilestones.Platform,
               zone: TimeZone = .current) {
        guard enabled else { return }
        state.withLock { s in
            guard eligible, consent() else { clear(&s); return }
            loadIfNeeded(&s)
            guard !s.closed, !s.needsLoad, s.ledger == nil else { return }
            s.ledger = RetentionMilestones(start: now(), timeZone: zone, entryBuild: build,
                                           platform: platform, eligible: eligible, enabled: enabled)
            persist(&s)
        }
    }

    /// Foreground/touch activity extends session one. No touches, UI details
    /// or coordinates are stored. Flush activity at backgrounding, not per tap.
    func activity(checkpoint: Bool = false, touch: Bool = false) {
        guard enabled else { return }
        state.withLock { s in
            if touch, s.ledger?.firstSessionOpen != true { return }
            let date = now()
            guard valid(&s, at: date) else { return }
            if !checkpoint { s.ledger?.activity(at: date) }
            if checkpoint { persist(&s) }
        }
    }

    /// A typed boundary prevents passing any content. A token is a fresh
    /// operation nonce, unrelated to the task, habit or entry being saved.
    @discardableResult
    func saved(_ action: Action, token: UUID = UUID()) -> UUID? {
        guard enabled else { return nil }
        return state.withLock { s in
            let date = now()
            guard valid(&s, at: date) else { return nil }
            // Setup is a single first-capture slot even after a relaunch
            // between writing a journal block and checkpointing the draft.
            let operation = action == .setupCapture ? s.ledger?.setupToken : token
            guard let operation, let accepted = s.ledger?.record(at: date, token: operation) else { return nil }
            persist(&s)
            return s.closed ? nil : accepted
        }
    }

    func undo(_ token: UUID) {
        guard enabled else { return }
        state.withLock { s in
            let date = now()
            guard valid(&s, at: date) else { return }
            s.ledger?.undo(token, at: date)
            persist(&s)
        }
    }

    func snapshot() -> [RetentionMilestones.Milestone] {
        guard enabled else { return [] }
        return state.withLock { s in
            let date = now()
            guard valid(&s, at: date) else { return [] }
            return s.ledger?.milestones(at: date) ?? []
        }
    }

    func revoke() { state.withLock { clear(&$0) } }

    private func valid(_ s: inout State, at date: Date) -> Bool {
        loadIfNeeded(&s)
        guard let ledger = s.ledger else { return false }
        guard consent(), !ledger.isExpired(at: date) else { clear(&s); return false }
        return true
    }

    private func clear(_ s: inout State) {
        s = State(closed: true)
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    private func persist(_ s: inout State) {
        guard let ledger = s.ledger, let file else { clear(&s); return }
        do {
            var folder = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try folder.setResourceValues(flags)
            let data = try JSONEncoder().encode(ledger)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
        } catch {
            // Atomic writes leave the previous checkpoint intact. Retry the
            // in-memory ledger at the next checkpoint or successful action.
            return
        }
    }
}
