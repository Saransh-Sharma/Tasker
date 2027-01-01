import Foundation
import CoreData
import CryptoKit
import LifeBoardContracts

#if canImport(WatchConnectivity) && os(iOS)
import WatchConnectivity

/// Durable, file-protected holding area for captures that cannot be committed
/// immediately. It keeps private payloads out of UserDefaults and diagnostics.
actor WatchCaptureRecoveryStore {
    private var records: [WatchCaptureRecoveryRecord] = []
    private let fileURL: URL

    init(fileManager: FileManager = .default) {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = support.appendingPathComponent("LifeBoardWatchCaptureRecovery", isDirectory: true)
        try? fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        fileURL = directory.appendingPathComponent("recovery.json")
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder.watchCapture.decode([WatchCaptureRecoveryRecord].self, from: data) {
            records = decoded
        }
    }

    func all() -> [WatchCaptureRecoveryRecord] { records }

    func upsert(_ record: WatchCaptureRecoveryRecord) {
        if let captureID = record.captureID,
           let index = records.firstIndex(where: { $0.captureID == captureID }) {
            records[index] = record
        } else {
            records.append(record)
        }
        persist()
    }

    func remove(captureID: UUID) {
        records.removeAll { $0.captureID == captureID }
        persist()
    }

    func remove(id: UUID) {
        records.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        do {
            let data = try JSONEncoder.watchCapture.encode(records)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: fileURL.path
            )
        } catch {
            logDebug("WATCH_CAPTURE recovery_store_unavailable")
        }
    }
}

/// The phone-side import boundary for Watch journal captures. Canonical
/// Journal storage is committed before an acknowledgement is created.
actor WatchCaptureImporter {
    enum ImportFailure: Error { case unsupportedEnvelope, missingAudio }

    private let repository: any PhaseIIRepository
    private let container: NSPersistentContainer

    init(repository: any PhaseIIRepository, container: NSPersistentContainer) {
        self.repository = repository
        self.container = container
    }

    func importCapture(
        _ envelope: WatchCaptureEnvelope,
        audioURL: URL? = nil
    ) async throws -> WatchCaptureReceipt {
        guard envelope.schemaVersion == WatchCaptureEnvelope.schemaVersion else {
            throw ImportFailure.unsupportedEnvelope
        }
        if let existing = try await existingReceipt(captureID: envelope.captureID) {
            return WatchCaptureReceipt(
                captureID: envelope.captureID,
                importedEntryID: existing,
                kind: envelope.kind
            )
        }

        let calendar = Calendar.current
        let dayDate = calendar.startOfDay(for: envelope.createdAtUTC)
        var day = try await repository.fetchJournalDay(containing: dayDate)
            ?? JournalDayValue(day: dayDate)
        let now = Date()

        switch envelope.kind {
        case .mood:
            let mood = envelope.moodValue.flatMap(JournalMood.init(rawValue:)) ?? .none
            day.blocks.append(.init(
                id: envelope.captureID,
                dayID: day.id,
                kind: .mood,
                mood: mood,
                createdAt: envelope.createdAtUTC,
                updatedAt: now,
                ordinal: day.blocks.count
            ))
        case .speak:
            let text = envelope.text?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? envelope.textPreview?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? "Watch thought"
            day.blocks.append(.init(
                id: envelope.captureID,
                dayID: day.id,
                kind: .voice,
                text: text,
                createdAt: envelope.createdAtUTC,
                updatedAt: now,
                ordinal: day.blocks.count
            ))
        case .audio:
            guard let audioURL else { throw ImportFailure.missingAudio }
            let mediaID = envelope.audioManifest?.audioAssetID ?? UUID()
            let destination = try Self.persistAudio(from: audioURL, mediaID: mediaID)
            day.media.append(.init(
                id: mediaID,
                dayID: day.id,
                kind: .audio,
                relativePath: destination.lastPathComponent,
                duration: envelope.audioManifest?.duration,
                createdAt: envelope.createdAtUTC,
                syncPolicy: .protectedLocalOnly
            ))
            day.blocks.append(.init(
                id: envelope.captureID,
                dayID: day.id,
                kind: .audio,
                text: envelope.text,
                mediaID: mediaID,
                createdAt: envelope.createdAtUTC,
                updatedAt: now,
                ordinal: day.blocks.count
            ))
        }
        day.updatedAt = now
        try await repository.saveJournalDay(day)
        try await saveReceipt(envelope: envelope, importedDayID: day.id)
        return WatchCaptureReceipt(
            captureID: envelope.captureID,
            importedEntryID: day.id,
            importedAtUTC: now,
            kind: envelope.kind
        )
    }

    private func existingReceipt(captureID: UUID) async throws -> UUID? {
        let context = container.newBackgroundContext()
        return try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(entityName: "WatchImportReceipt")
            request.predicate = NSPredicate(format: "captureID == %@", captureID.uuidString)
            request.fetchLimit = 1
            return try context.fetch(request).first?.value(forKey: "importedDayID") as? UUID
        }
    }

    private func saveReceipt(envelope: WatchCaptureEnvelope, importedDayID: UUID) async throws {
        let encoded = try JSONEncoder.watchCapture.encode(envelope)
        let hash = SHA256.hash(data: encoded).map { String(format: "%02x", $0) }.joined()
        let context = container.newBackgroundContext()
        try await context.perform {
            let object = NSEntityDescription.insertNewObject(forEntityName: "WatchImportReceipt", into: context)
            object.setValue(UUID(), forKey: "id")
            object.setValue(envelope.captureID.uuidString, forKey: "captureID")
            object.setValue(hash, forKey: "importHash")
            object.setValue(importedDayID, forKey: "importedDayID")
            object.setValue(Date(), forKey: "importedAt")
            try context.save()
        }
    }

    private static func persistAudio(from source: URL, mediaID: UUID) throws -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = support.appendingPathComponent("LifeBoardJournalAudio", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        let destination = directory.appendingPathComponent(mediaID.uuidString).appendingPathExtension("m4a")
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: source, to: destination)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: destination.path
        )
        return destination
    }
}

/// Single owner of WCSession for task snapshots, journal capture, fasting,
/// wellness and future receipt traffic. This prevents delegate replacement
/// from silently dropping transfers.
final class WatchConnectivityCoordinator: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchConnectivityCoordinator()

    private var pendingTransfers: [String: Data] = [:]
    private var pendingAudioEnvelopes: [UUID: WatchCaptureEnvelope] = [:]
    private let lock = NSLock()
    private var importer: WatchCaptureImporter?
    private var behaviorWorkspaceID: UUID?
    private var inFlightBehaviors = Set<UUID>()
    private var resolveBehaviorOccurrence: (
        @Sendable (
            BehaviorOccurrenceActionCommand,
            @escaping @Sendable (Result<Void, Error>) -> Void
        ) -> Void
    )?
    private var resolveFasting: (
        @Sendable (
            FastingWatchCommand,
            @escaping @Sendable (Result<Void, Error>) -> Void
        ) -> Void
    )?
    private var resolveRoutine: (
        @Sendable (
            RoutineWatchCommand,
            @escaping @Sendable (Result<Void, Error>) -> Void
        ) -> Void
    )?
    private let recoveryStore = WatchCaptureRecoveryStore()

    private override init() { super.init() }

    func configure(
        repository: any PhaseIIRepository,
        container: NSPersistentContainer,
        resolveBehaviorOccurrence: @escaping @Sendable (
            BehaviorOccurrenceActionCommand,
            @escaping @Sendable (Result<Void, Error>) -> Void
        ) -> Void,
        resolveFasting: @escaping @Sendable (
            FastingWatchCommand,
            @escaping @Sendable (Result<Void, Error>) -> Void
        ) -> Void,
        resolveRoutine: @escaping @Sendable (
            RoutineWatchCommand,
            @escaping @Sendable (Result<Void, Error>) -> Void
        ) -> Void
    ) {
        lock.lock()
        importer = WatchCaptureImporter(repository: repository, container: container)
        behaviorWorkspaceID = BehaviorOccurrenceWorkspace.id(in: container)
        self.resolveBehaviorOccurrence = resolveBehaviorOccurrence
        self.resolveFasting = resolveFasting
        self.resolveRoutine = resolveRoutine
        lock.unlock()
        activate()
        Task { await restorePendingCaptures() }
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        if session.activationState == .notActivated { session.activate() }
    }

    func sendTaskListSnapshot(_ snapshot: TaskListWidgetSnapshot) {
        send(snapshot, fileName: AppGroupConstants.taskListSnapshotFileName)
    }

    func sendGamificationSnapshot(_ snapshot: GamificationWidgetSnapshot) {
        send(snapshot, fileName: AppGroupConstants.snapshotFileName)
    }

    func journalRecoveryRecords() async -> [WatchCaptureRecoveryRecord] {
        await recoveryStore.all().sorted { $0.receivedAtUTC > $1.receivedAtUTC }
    }

    func retryJournalRecovery() async {
        await restorePendingCaptures()
    }

    func discardJournalRecoveryRecord(id: UUID) async {
        await recoveryStore.remove(id: id)
        NotificationCenter.default.post(name: .lifeboardJournalWatchCaptureNeedsAttention, object: nil)
    }

    private func send<T: Encodable>(_ value: T, fileName: String) {
        guard let data = try? JSONEncoder().encode(value), WCSession.isSupported() else { return }
        let session = WCSession.default
        activate()
        guard session.activationState == .activated else {
            lock.lock(); pendingTransfers[fileName] = data; lock.unlock()
            return
        }
        transfer(data: data, fileName: fileName, session: session)
    }

    private func transfer(data: Data, fileName: String, session: WCSession) {
        guard session.isPaired, session.isWatchAppInstalled else { return }
        do {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(fileName)
            try data.write(to: url, options: .atomic)
            session.transferFile(url, metadata: ["snapshotFileName": fileName])
        } catch {
            logDebug("WATCH_SYNC transfer_failed file=\(fileName)")
        }
    }

    private func accept(_ envelope: WatchCaptureEnvelope, audioURL: URL? = nil) {
        lock.lock(); let importer = importer; lock.unlock()
        guard let importer else { return }
        Task {
            do {
                let receipt = try await importer.importCapture(envelope, audioURL: audioURL)
                await self.recoveryStore.remove(captureID: envelope.captureID)
                self.removePendingAudioEnvelope(captureID: envelope.captureID)
                WCSession.default.transferUserInfo(try receipt.userInfoPayload(namespace: .lifeBoard))
                NotificationCenter.default.post(name: .lifeboardJournalWatchCaptureImported, object: receipt)
            } catch WatchCaptureImporter.ImportFailure.missingAudio {
                self.storePendingAudioEnvelope(envelope)
                await self.recoveryStore.upsert(.init(reason: .awaitingAudio, envelope: envelope))
                NotificationCenter.default.post(name: .lifeboardJournalWatchCaptureNeedsAttention, object: envelope.captureID)
            } catch WatchCaptureImporter.ImportFailure.unsupportedEnvelope {
                let payload = try? JSONEncoder.watchCapture.encode(envelope)
                await self.recoveryStore.upsert(.init(
                    reason: .unsupportedSchema,
                    envelope: envelope,
                    protectedPayload: payload
                ))
                NotificationCenter.default.post(name: .lifeboardJournalWatchCaptureNeedsAttention, object: envelope.captureID)
            } catch {
                await self.recoveryStore.upsert(.init(reason: .persistenceUnavailable, envelope: envelope))
                logDebug("WATCH_CAPTURE import_failed capture=\(envelope.captureID.uuidString)")
                NotificationCenter.default.post(name: .lifeboardJournalWatchCaptureNeedsAttention, object: envelope.captureID)
            }
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if let command = BehaviorOccurrenceActionCommand.decodeWatchUserInfo(userInfo) {
            acceptBehaviorOccurrence(command)
            return
        }
        if let command = FastingWatchCommand.decodeWatchUserInfo(userInfo) {
            acceptFasting(command)
            return
        }
        if let command = RoutineWatchCommand.decodeWatchUserInfo(userInfo) {
            acceptRoutine(command)
            return
        }
        do {
            let envelope = try WatchCaptureEnvelope.decoded(
                from: userInfo,
                namespace: .lifeBoard,
                acceptingLegacyNamespaces: []
            )
            accept(envelope)
        } catch {
            quarantineMalformedPayload(userInfo[WatchCaptureTransportNamespace.lifeBoard.capturePayloadKey] as? Data)
        }
    }

    private func acceptBehaviorOccurrence(_ command: BehaviorOccurrenceActionCommand) {
        lock.lock()
        guard let resolver = resolveBehaviorOccurrence,
              command.origin == nil || command.origin?.workspaceID == behaviorWorkspaceID,
              inFlightBehaviors.insert(command.commandID).inserted else {
            lock.unlock()
            return
        }
        lock.unlock()
        resolver(command) { [weak self] result in
            guard let self else { return }
            self.lock.lock()
            self.inFlightBehaviors.remove(command.commandID)
            let active = self.behaviorWorkspaceID
            self.lock.unlock()
            let state: BehaviorOccurrenceAcknowledgement.State
            switch result {
            case .success: state = .saved
            case .failure(let error):
                switch error as? HabitRuntimeError {
                case .habitNotFound?, .occurrenceNotFound?, .scheduleTemplateNotFound?: state = .unavailable
                default: return
                }
            }
            if let origin = command.origin, origin.workspaceID == active {
                let receipt = BehaviorOccurrenceAcknowledgement(
                    commandID: command.commandID, workspaceID: origin.workspaceID, state: state
                )
                if let data = try? JSONEncoder().encode(receipt) {
                    WCSession.default.transferUserInfo([BehaviorOccurrenceAcknowledgement.key: data])
                }
            }
            TaskListWidgetSnapshotService.shared.scheduleRefresh(reason: "behavior_watch_resolution")
        }
    }

    private func acceptFasting(_ command: FastingWatchCommand) {
        guard command.expiresAt > Date() else { return }
        guard TaskListWidgetSnapshot.load().activeFastingSession?.sessionID == command.sessionID else {
            return
        }
        lock.lock()
        let resolver = resolveFasting
        lock.unlock()
        guard let resolver else { return }
        resolver(command) { result in
            guard case .success = result else { return }
            TaskListWidgetSnapshotService.shared.scheduleRefresh(reason: "fasting_watch_resolution")
        }
    }

    private func acceptRoutine(_ command: RoutineWatchCommand) {
        guard command.expiresAt > Date() else { return }
        guard TaskListWidgetSnapshot.load().activeRoutineRun?.runID == command.runID else {
            return
        }
        lock.lock()
        let resolver = resolveRoutine
        lock.unlock()
        guard let resolver else { return }
        resolver(command) { result in
            guard case .success = result else { return }
            TaskListWidgetSnapshotService.shared.scheduleRefresh(reason: "routine_watch_resolution")
        }
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let metadata = file.metadata ?? [:]
        var envelope = try? WatchCaptureEnvelope.decoded(
            from: metadata,
            namespace: .lifeBoard,
            acceptingLegacyNamespaces: []
        )
        if envelope == nil,
           let captureIDText = metadata[WatchCaptureTransportNamespace.lifeBoard.captureIDKey] as? String,
           let captureID = UUID(uuidString: captureIDText) {
            lock.lock(); envelope = pendingAudioEnvelopes.removeValue(forKey: captureID); lock.unlock()
        }
        guard let envelope else {
            quarantineMalformedPayload(metadata[WatchCaptureTransportNamespace.lifeBoard.capturePayloadKey] as? Data)
            return
        }
        accept(envelope, audioURL: file.fileURL)
    }

    private func storePendingAudioEnvelope(_ envelope: WatchCaptureEnvelope) {
        lock.lock()
        pendingAudioEnvelopes[envelope.captureID] = envelope
        lock.unlock()
    }

    private func removePendingAudioEnvelope(captureID: UUID) {
        lock.lock()
        pendingAudioEnvelopes.removeValue(forKey: captureID)
        lock.unlock()
    }

    private func quarantineMalformedPayload(_ payload: Data?) {
        Task {
            await recoveryStore.upsert(.init(reason: .malformedPayload, protectedPayload: payload))
            NotificationCenter.default.post(name: .lifeboardJournalWatchCaptureNeedsAttention, object: nil)
        }
    }

    private func restorePendingCaptures() async {
        let records = await recoveryStore.all()
        for record in records where record.isRetryable {
            guard let envelope = record.envelope else { continue }
            if envelope.kind == .audio {
                storePendingAudioEnvelope(envelope)
            } else {
                accept(envelope)
            }
        }
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else { return }
        lock.lock(); let pending = pendingTransfers; pendingTransfers.removeAll(); lock.unlock()
        for (fileName, data) in pending { transfer(data: data, fileName: fileName, session: session) }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}

typealias WatchWidgetSnapshotSync = WatchConnectivityCoordinator

extension Notification.Name {
    static let lifeboardJournalWatchCaptureImported = Notification.Name("LifeBoardJournalWatchCaptureImported")
    static let lifeboardJournalWatchCaptureNeedsAttention = Notification.Name("LifeBoardJournalWatchCaptureNeedsAttention")
}
#endif
