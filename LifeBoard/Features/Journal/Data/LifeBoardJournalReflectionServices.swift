import Foundation
import CryptoKit
import LifeBoardDomain
import Security

/// Protected local state for evidence-linked proactive reflection cards.
/// The primary Journal remains in Core Data; this file only stores reversible
/// presentation feedback and decision-follow-up state.
public actor LocalProactiveReflectionRepository {
    public struct State: Codable, Equatable, Sendable {
        public var feedback: [String: ReflectionCardFeedback]
        public var followUps: [DecisionFollowUpState]

        public init(
            feedback: [String: ReflectionCardFeedback] = [:],
            followUps: [DecisionFollowUpState] = []
        ) {
            self.feedback = feedback
            self.followUps = followUps
        }
    }

    private struct Envelope: Codable {
        var schemaVersion = 1
        var state: State
    }

    private let fileURL: URL

    public init(rootURL: URL? = nil) throws {
        let directory: URL
        if let rootURL {
            directory = rootURL
        } else {
            guard let applicationSupport = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first else {
                throw JournalExportFailure.unableToCreateProtectedFile
            }
            directory = applicationSupport.appendingPathComponent("LifeBoard/JournalDerived", isDirectory: true)
        }
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        fileURL = directory.appendingPathComponent("ProactiveReflections.v1.json", isDirectory: false)
    }

    public func load() throws -> State {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return State() }
        do {
            let envelope = try JSONDecoder.lifeBoardJournal.decode(
                Envelope.self,
                from: Data(contentsOf: fileURL)
            )
            guard envelope.schemaVersion == 1 else { throw JournalExportFailure.encodingFailed }
            return envelope.state
        } catch {
            let quarantine = fileURL.deletingPathExtension()
                .appendingPathExtension("corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: quarantine)
            return State()
        }
    }

    public func save(_ state: State) throws {
        do {
            let data = try JSONEncoder.lifeBoardJournal.encode(Envelope(state: state))
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: fileURL.path
            )
        } catch {
            throw JournalExportFailure.unableToCreateProtectedFile
        }
    }
}

/// Protected, local-only version history for deterministic weekly reflections.
/// This derived store is intentionally separate from the synced Journal schema.
public actor LocalWeeklyReflectionHistoryRepository: WeeklyReflectionHistoryRepository {
    private struct Envelope: Codable {
        var schemaVersion = 1
        var reports: [WeeklyReflectionReport]
    }

    private let fileURL: URL
    private let calendar: Calendar

    public init(rootURL: URL? = nil, calendar: Calendar = .current) throws {
        let baseURL: URL
        if let rootURL {
            baseURL = rootURL
        } else {
            guard let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
                throw JournalExportFailure.unableToCreateProtectedFile
            }
            baseURL = applicationSupport.appendingPathComponent("LifeBoard/JournalDerived", isDirectory: true)
        }
        try Self.prepareProtectedDirectory(baseURL)
        fileURL = baseURL.appendingPathComponent("WeeklyReflections.v1.json", isDirectory: false)
        self.calendar = calendar
    }

    public func reports(weekContaining date: Date? = nil) async throws -> [WeeklyReflectionReport] {
        try Task.checkCancellation()
        let values = try load()
        guard let date else { return values.sorted(by: Self.newestFirst) }
        let week = Self.weekInterval(containing: date, calendar: calendar)
        return values
            .filter { week.contains($0.weekStart) }
            .sorted { lhs, rhs in
                lhs.version == rhs.version ? lhs.createdAt > rhs.createdAt : lhs.version > rhs.version
            }
    }

    public func save(_ report: WeeklyReflectionReport) async throws {
        try Task.checkCancellation()
        var values = try load()
        values.removeAll { $0.id == report.id }
        values.append(report)
        try persist(values.sorted(by: Self.newestFirst))
    }

    public func delete(id: UUID) async throws {
        try Task.checkCancellation()
        var values = try load()
        values.removeAll { $0.id == id }
        try persist(values)
    }

    // Read and merge inside one actor turn so a concurrent takeaway is retained.
    func insertMissing(_ incoming: [WeeklyReflectionReport]) throws {
        guard !incoming.isEmpty else { return }
        var values = try load()
        var ids = Set(values.map(\.id))
        let additions = incoming.filter { ids.insert($0.id).inserted }
        guard !additions.isEmpty else { return }
        values.append(contentsOf: additions)
        try persist(values.sorted(by: Self.newestFirst))
    }

    public func replaceAll(_ reports: [WeeklyReflectionReport]) async throws {
        try Task.checkCancellation()
        try persist(reports.sorted(by: Self.newestFirst))
    }

    private func load() throws -> [WeeklyReflectionReport] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        do {
            let data = try Data(contentsOf: fileURL)
            let envelope = try JSONDecoder.lifeBoardJournal.decode(Envelope.self, from: data)
            guard envelope.schemaVersion == 1 else { throw JournalExportFailure.encodingFailed }
            return envelope.reports
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A malformed derived file must never damage primary Journal data.
            let quarantine = fileURL.deletingPathExtension()
                .appendingPathExtension("corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: quarantine)
            return []
        }
    }

    private func persist(_ reports: [WeeklyReflectionReport]) throws {
        do {
            let data = try JSONEncoder.lifeBoardJournal.encode(Envelope(reports: reports))
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: fileURL.path
            )
        } catch {
            throw JournalExportFailure.unableToCreateProtectedFile
        }
    }

    private static func prepareProtectedDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
    }

    private static func weekInterval(containing date: Date, calendar input: Calendar) -> DateInterval {
        var calendar = input
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        let monday = calendar.date(byAdding: .day, value: -((weekday + 5) % 7), to: day) ?? day
        let end = calendar.date(byAdding: .day, value: 7, to: monday) ?? monday.addingTimeInterval(604_800)
        return DateInterval(start: monday, end: end)
    }

    private static func newestFirst(_ lhs: WeeklyReflectionReport, _ rhs: WeeklyReflectionReport) -> Bool {
        lhs.weekStart == rhs.weekStart ? lhs.version > rhs.version : lhs.weekStart > rhs.weekStart
    }
}

public actor LocalJournalExportService: JournalExporting {
    private struct ExportEnvelope: Codable {
        var schemaVersion = 1
        var generatedAt: Date
        var report: WeeklyReflectionReport
        var entries: [ExportEntry]
        var redactedSensitiveFields: Bool
    }

    private struct ExportEntry: Codable {
        var id: UUID
        var date: Date
        var title: String?
        var text: String
        var isStarred: Bool
        var mood: String?
        var energy: Int?
        var audioTranscriptions: [String]?
    }

    private let exportDirectory: URL

    public init(rootURL: URL? = nil) throws {
        let root: URL
        if let rootURL {
            root = rootURL
        } else {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("LifeBoardProtectedExports", isDirectory: true)
        }
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        exportDirectory = root
    }

    public func export(_ request: JournalExportRequest) async throws -> JournalExportReceipt {
        try Task.checkCancellation()
        let selectedIDs = request.report.sourceSelection.includedEntryIDs
        let selected = request.entries
            .filter { selectedIDs.contains($0.id) }
            .sorted { $0.date < $1.date }
        guard request.report.density == .empty || selected.isEmpty == false else {
            throw JournalExportFailure.noSelectedEvidence
        }
        let redactsSensitive = request.includesSensitiveFields == false
        let envelope = ExportEnvelope(
            generatedAt: Date(),
            report: sanitizedReport(request.report),
            entries: selected.map { exportEntry($0, includesSensitiveFields: request.includesSensitiveFields) },
            redactedSensitiveFields: redactsSensitive
        )
        let data: Data
        switch request.format {
        case .json:
            data = try JSONEncoder.lifeBoardJournal.encode(envelope)
        case .markdown:
            data = Data(markdown(envelope).utf8)
        case .csv:
            data = Data(csv(envelope).utf8)
        case .pdf:
            let value = markdown(envelope)
            data = await MainActor.run { JournalPDFRenderer.render(text: value) }
        }
        try Task.checkCancellation()
        let fileURL = exportDirectory.appendingPathComponent(filename(for: request), isDirectory: false)
        do {
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: fileURL.path
            )
        } catch {
            throw JournalExportFailure.unableToCreateProtectedFile
        }
        return JournalExportReceipt(
            fileURL: fileURL,
            format: request.format,
            redactedSensitiveFields: redactsSensitive
        )
    }

    private func exportEntry(_ entry: JournalEntrySnapshot, includesSensitiveFields: Bool) -> ExportEntry {
        let transcripts = entry.attachments.compactMap { attachment in
            attachment.kind == .audio ? attachment.transcription : nil
        }
        return ExportEntry(
            id: entry.id,
            date: entry.date,
            title: entry.title,
            text: entry.text,
            isStarred: entry.isStarred,
            mood: includesSensitiveFields ? entry.mood?.rawValue : nil,
            energy: includesSensitiveFields ? entry.energy : nil,
            audioTranscriptions: includesSensitiveFields && transcripts.isEmpty == false ? transcripts : nil
        )
    }

    private func sanitizedReport(_ report: WeeklyReflectionReport) -> WeeklyReflectionReport {
        var value = report
        // Stable source IDs are useful inside LifeBoard but not needed in a portable document.
        value.sourceSelection.includedEntryIDs = []
        return value
    }

    private func filename(for request: JournalExportRequest) -> String {
        let date = request.report.weekStart.formatted(.iso8601.year().month().day())
        return "LifeBoard-Journal-Week-\(date)-v\(request.report.version).\(request.format.rawValue)"
    }

    private func markdown(_ envelope: ExportEnvelope) -> String {
        var lines = [
            "# " + String(localized: "Week summary"),
            "",
            "**Week:** \(envelope.report.weekStart.formatted(date: .long, time: .omitted)) – \(envelope.report.weekEnd.formatted(date: .long, time: .omitted))",
            "**Version:** \(envelope.report.version)",
            "**" + String(localized: "Coverage") + ":** " + Self.densityTitle(envelope.report.density),
            "",
            envelope.report.summary
        ]
        if let takeaway = envelope.report.takeaway, takeaway.isEmpty == false {
            lines += ["", "## Takeaway", "", takeaway]
        }
        if envelope.redactedSensitiveFields {
            lines += ["", "> " + String(localized: "Mood, energy, transcripts, and media were left out.")]
        }
        for entry in envelope.entries {
            lines += ["", "## \(entry.date.formatted(date: .long, time: .omitted))", "", entry.text]
            if let mood = entry.mood { lines.append("\nMood: \(mood)") }
            if let energy = entry.energy { lines.append("Energy: \(energy)/5") }
            for transcript in entry.audioTranscriptions ?? [] { lines.append("\nAudio transcript: \(transcript)") }
        }
        return lines.joined(separator: "\n")
    }

    /// The raw value is a storage key; this is what the exported document says.
    private static func densityTitle(_ density: WeeklyReflectionReport.Density) -> String {
        switch density {
        case .empty: String(localized: "Nothing yet")
        case .light: String(localized: "A few days")
        case .full: String(localized: "Full week")
        }
    }

    private func csv(_ envelope: ExportEnvelope) -> String {
        var rows = ["entry_id,date,title,text,starred,mood,energy,audio_transcriptions"]
        for entry in envelope.entries {
            rows.append([
                entry.id.uuidString,
                entry.date.formatted(.iso8601),
                entry.title ?? "",
                entry.text,
                entry.isStarred ? "true" : "false",
                entry.mood ?? "",
                entry.energy.map(String.init) ?? "",
                (entry.audioTranscriptions ?? []).joined(separator: " | ")
            ].map(Self.csvField).joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }

    private static func csvField(_ value: String) -> String {
        "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}

/// Protected, local recovery metadata. No page text, passphrase or attachment data.
struct JournalImportResume: Codable, Sendable {
    let archiveKey: String
    var copies: [UUID: UUID] = [:]
    var keepBoth: Set<UUID> = []
    var audioNames: [UUID: UUID] = [:]

    mutating func copyID(for id: UUID) -> UUID {
        if let saved = copies[id] { return saved }
        let newID = UUID()
        copies[id] = newID
        return newID
    }
}

public actor LocalJournalBackupService: JournalBackupServicing {
    private struct EncryptedEnvelope: Codable {
        var formatVersion: Int
        var kdfIterations: Int
        var salt: Data
        var sealedPayload: Data
    }

    private let backupDirectory: URL
    private let audioDirectory: URL
    private let kdfIterations: Int
    private let maximumMediaBytes = 100 * 1_024 * 1_024
    private let maximumArchiveBytes = 750 * 1_024 * 1_024

    public init(rootURL: URL? = nil, audioRootURL: URL? = nil, kdfIterations: Int = 100_000) throws {
        guard (100...500_000).contains(kdfIterations) else { throw JournalBackupFailure.malformedArchive }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        backupDirectory = rootURL ?? support.appendingPathComponent("LifeBoard/JournalBackups", isDirectory: true)
        audioDirectory = audioRootURL ?? support.appendingPathComponent("LifeBoardJournalAudio", isDirectory: true)
        self.kdfIterations = kdfIterations
        try Self.prepareProtectedDirectory(backupDirectory)
        try Self.prepareProtectedDirectory(audioDirectory)
    }

    public func createBackup(
        days: [JournalDayValue],
        reflections: [WeeklyReflectionReport],
        passphrase: String
    ) async throws -> JournalBackupReceipt {
        try validatePassphrase(passphrase)
        try Self.validate(days: days)
        var audioPayloads: [UUID: Data] = [:]
        var totalBytes = 0
        for media in days.flatMap(\.media) where media.kind == .audio {
            try Task.checkCancellation()
            guard let relativePath = media.relativePath else { continue }
            let url = try safeAudioURL(relativePath: relativePath)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            guard data.count <= maximumMediaBytes else { throw JournalBackupFailure.payloadTooLarge }
            totalBytes += data.count
            guard totalBytes <= maximumArchiveBytes else { throw JournalBackupFailure.payloadTooLarge }
            audioPayloads[media.id] = data
        }
        let archive = JournalBackupArchive(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown",
            days: days,
            reflectionReports: reflections,
            audioPayloads: audioPayloads
        )
        let plaintext = try JSONEncoder.lifeBoardJournal.encode(archive)
        guard plaintext.count <= maximumArchiveBytes else { throw JournalBackupFailure.payloadTooLarge }
        let salt = Self.randomData(count: 16)
        let key = try await Self.deriveKey(passphrase: passphrase, salt: salt, iterations: kdfIterations)
        let sealed = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealed.combined else { throw JournalBackupFailure.protectedFileFailure }
        let envelope = EncryptedEnvelope(
            formatVersion: 1,
            kdfIterations: kdfIterations,
            salt: salt,
            sealedPayload: combined
        )
        let data = try JSONEncoder.lifeBoardJournal.encode(envelope)
        let stamp = archive.createdAt.formatted(.iso8601.year().month().day().dateSeparator(.dash))
        let url = backupDirectory.appendingPathComponent("LifeBoard-Journal-\(stamp).lifeboardjournal")
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        } catch {
            throw JournalBackupFailure.protectedFileFailure
        }
        return JournalBackupReceipt(fileURL: url, dayCount: days.count, audioCount: audioPayloads.count)
    }

    public func restoreBackup(
        from fileURL: URL,
        passphrase: String,
        duplicatePolicy: JournalBackupDuplicatePolicy,
        applyingTo applier: any JournalBackupImportApplying,
        reflectionRepository: any WeeklyReflectionHistoryRepository
    ) async throws -> JournalImportReceipt {
        let archive = try await inspectBackup(from: fileURL, passphrase: passphrase)
        return try await applyInspected(archive, duplicatePolicy: duplicatePolicy,
                                         applyingTo: applier, reflectionRepository: reflectionRepository)
    }

    func inspectBackup(from fileURL: URL, passphrase: String) async throws -> JournalBackupArchive {
        try await inspectForReview(from: fileURL, passphrase: passphrase).archive
    }

    func inspectForReview(from fileURL: URL, passphrase: String) async throws
        -> (archive: JournalBackupArchive, resume: JournalImportResume) {
        try validatePassphrase(passphrase)
        let accessed = fileURL.startAccessingSecurityScopedResource()
        defer { if accessed { fileURL.stopAccessingSecurityScopedResource() } }
        let envelope: EncryptedEnvelope
        do {
            let data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
            guard data.count <= maximumArchiveBytes else { throw JournalBackupFailure.payloadTooLarge }
            envelope = try JSONDecoder.lifeBoardJournal.decode(EncryptedEnvelope.self, from: data)
        } catch let error as JournalBackupFailure {
            throw error
        } catch {
            throw JournalBackupFailure.malformedArchive
        }
        guard envelope.formatVersion == 1 else { throw JournalBackupFailure.unsupportedVersion }
        guard envelope.salt.count == 16,
              (100...500_000).contains(envelope.kdfIterations) else { throw JournalBackupFailure.malformedArchive }
        let archive: JournalBackupArchive
        do {
            let key = try await Self.deriveKey(
                passphrase: passphrase,
                salt: envelope.salt,
                iterations: envelope.kdfIterations
            )
            let box = try AES.GCM.SealedBox(combined: envelope.sealedPayload)
            let plaintext = try AES.GCM.open(box, using: key)
            archive = try JSONDecoder.lifeBoardJournal.decode(JournalBackupArchive.self, from: plaintext)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw JournalBackupFailure.authenticationFailed
        }
        guard archive.schemaVersion == 1 else { throw JournalBackupFailure.unsupportedVersion }
        try Self.validate(days: archive.days)
        try Self.validate(audioPayloads: archive.audioPayloads, maximumBytes: maximumMediaBytes, maximumTotal: maximumArchiveBytes)

        try Task.checkCancellation()
        // Bind retries to these authenticated bytes, never the external file name.
        let key = SHA256.hash(data: envelope.sealedPayload).map { String(format: "%02x", $0) }.joined()
        let url = recoveryURL(for: key)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return (archive, JournalImportResume(archiveKey: key))
        }
        let saved = try JSONDecoder().decode(JournalImportResume.self, from: Data(contentsOf: url))
        guard saved.archiveKey == key else { throw JournalBackupFailure.invalidIdentity }
        return (archive, saved)
    }

    private func recoveryURL(for key: String) -> URL {
        backupDirectory.appendingPathComponent(".import-" + key + ".json")
    }

    // A retry after process death must address exactly the same protected files.
    func checkpoint(_ resume: JournalImportResume) throws {
        guard resume.archiveKey.count == 64, resume.archiveKey.allSatisfy(\.isHexDigit) else {
            throw JournalBackupFailure.invalidIdentity
        }
        let url = recoveryURL(for: resume.archiveKey)
        try JSONEncoder().encode(resume).write(to: url, options: [.atomic, .completeFileProtection])
    }

    private var isImporting = false

    func applyInspected(
        _ archive: JournalBackupArchive,
        duplicatePolicy: JournalBackupDuplicatePolicy,
        applyingTo applier: any JournalBackupImportApplying,
        reflectionRepository: any WeeklyReflectionHistoryRepository,
        resume: JournalImportResume? = nil
    ) async throws -> JournalImportReceipt {
        guard !isImporting else { throw JournalBackupFailure.protectedFileFailure }
        isImporting = true
        defer { isImporting = false }
        try Task.checkCancellation()
        if let resume {
            try Self.validate(days: archive.days)
            try checkpoint(resume)
        }
        let previousReflections = try await reflectionRepository.reports(weekContaining: nil)
        try Task.checkCancellation()
        var days = archive.days
        var createdAudioURLs: [URL] = []
        var owners: [URL: UUID] = [:]
        do {
            for dayIndex in days.indices {
                for mediaIndex in days[dayIndex].media.indices where days[dayIndex].media[mediaIndex].kind == .audio {
                    let mediaID = days[dayIndex].media[mediaIndex].id
                    guard let payload = archive.audioPayloads[mediaID] else {
                        days[dayIndex].media[mediaIndex].relativePath = nil
                        continue
                    }
                    let name = (resume?.audioNames[mediaID] ?? UUID()).uuidString + ".m4a"
                    let url = audioDirectory.appendingPathComponent(name, isDirectory: false)
                    if FileManager.default.fileExists(atPath: url.path) {
                        guard resume?.audioNames[mediaID] != nil,
                              try Data(contentsOf: url, options: [.mappedIfSafe]) == payload else {
                            throw JournalBackupFailure.protectedFileFailure
                        }
                        days[dayIndex].media[mediaIndex].relativePath = name
                        continue
                    }
                    try payload.write(to: url, options: [.atomic, .completeFileProtection])
                    createdAudioURLs.append(url)
                    owners[url] = days[dayIndex].id
                    try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
                    days[dayIndex].media[mediaIndex].relativePath = name
                }
            }
        } catch {
            createdAudioURLs.forEach { try? FileManager.default.removeItem(at: $0) }
            throw JournalBackupFailure.protectedFileFailure
        }

        // Reviewed imports only insert. On interruption, the recovery record lets
        // the next authenticated retry finish missing reports without replacing
        // changes made locally or removing audio for days already committed.
        if resume != nil, let local = reflectionRepository as? LocalWeeklyReflectionHistoryRepository {
            let receipt: JournalImportReceipt
            do {
                try Task.checkCancellation()
                receipt = try await applier.importJournalDays(days, duplicatePolicy: .keepExisting)
            } catch {
                createdAudioURLs.forEach { try? FileManager.default.removeItem(at: $0) }
                throw error
            }
            let skipped = Set(receipt.skippedDayIDs)
            for (url, owner) in owners where skipped.contains(owner) {
                try? FileManager.default.removeItem(at: url)
            }
            try await local.insertMissing(archive.reflectionReports)
            return receipt
        }

        let mergedReflections = Self.mergeReflections(
            existing: previousReflections,
            imported: archive.reflectionReports,
            duplicatePolicy: duplicatePolicy
        )
        do {
            try Task.checkCancellation()
            try await reflectionRepository.replaceAll(mergedReflections)
            try Task.checkCancellation()
            let receipt = try await applier.importJournalDays(days, duplicatePolicy: duplicatePolicy)
            let skipped = Set(receipt.skippedDayIDs)
            for (url, owner) in owners where skipped.contains(owner) {
                try? FileManager.default.removeItem(at: url)
            }
            return receipt
        } catch {
            try? await reflectionRepository.replaceAll(previousReflections)
            createdAudioURLs.forEach { try? FileManager.default.removeItem(at: $0) }
            throw error
        }
    }

    private func validatePassphrase(_ passphrase: String) throws {
        guard passphrase.count >= 8 else { throw JournalBackupFailure.weakPassphrase }
    }

    private func safeAudioURL(relativePath: String) throws -> URL {
        guard relativePath == URL(fileURLWithPath: relativePath).lastPathComponent,
              relativePath.contains("/") == false,
              relativePath.contains("\\") == false else { throw JournalBackupFailure.unsafeMediaPath }
        return audioDirectory.appendingPathComponent(relativePath, isDirectory: false)
    }

    private static func validate(days: [JournalDayValue]) throws {
        var dayIDs = Set<UUID>()
        var blockIDs = Set<UUID>()
        var mediaIDs = Set<UUID>()
        for day in days {
            guard dayIDs.insert(day.id).inserted else { throw JournalBackupFailure.invalidIdentity }
            for block in day.blocks {
                guard block.dayID == day.id, blockIDs.insert(block.id).inserted else {
                    throw JournalBackupFailure.invalidIdentity
                }
            }
            for media in day.media {
                guard media.dayID == day.id, mediaIDs.insert(media.id).inserted else {
                    throw JournalBackupFailure.invalidIdentity
                }
                if let path = media.relativePath,
                   path != URL(fileURLWithPath: path).lastPathComponent || path.contains("/") || path.contains("\\") {
                    throw JournalBackupFailure.unsafeMediaPath
                }
            }
            let localMediaIDs = Set(day.media.map(\.id))
            guard day.blocks.compactMap(\.mediaID).allSatisfy(localMediaIDs.contains) else {
                throw JournalBackupFailure.invalidIdentity
            }
        }
    }

    private static func validate(
        audioPayloads: [UUID: Data],
        maximumBytes: Int,
        maximumTotal: Int
    ) throws {
        var total = 0
        for payload in audioPayloads.values {
            guard payload.count <= maximumBytes else { throw JournalBackupFailure.payloadTooLarge }
            total += payload.count
            guard total <= maximumTotal else { throw JournalBackupFailure.payloadTooLarge }
        }
    }

    private static func mergeReflections(
        existing: [WeeklyReflectionReport],
        imported: [WeeklyReflectionReport],
        duplicatePolicy: JournalBackupDuplicatePolicy
    ) -> [WeeklyReflectionReport] {
        var values = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        for report in imported {
            switch duplicatePolicy {
            case .keepExisting:
                if values[report.id] == nil { values[report.id] = report }
            case .replaceExisting:
                values[report.id] = report
            case .duplicateWithNewIDs:
                let copy = WeeklyReflectionReport(
                    weekStart: report.weekStart,
                    weekEnd: report.weekEnd,
                    density: report.density,
                    summary: report.summary,
                    takeaway: report.takeaway,
                    sourceSelection: .init(includedEntryIDs: [], excludesSensitiveEntries: true),
                    version: report.version,
                    createdAt: Date(),
                    dismissedAt: report.dismissedAt
                )
                values[copy.id] = copy
            }
        }
        return Array(values.values)
    }

    private static func deriveKey(passphrase: String, salt: Data, iterations: Int) async throws -> SymmetricKey {
        let passwordKey = SymmetricKey(data: Data(passphrase.utf8))
        let block = Data([0, 0, 0, 1])
        var u = Data(HMAC<SHA256>.authenticationCode(for: salt + block, using: passwordKey))
        var result = [UInt8](u)
        if iterations > 1 {
            for iteration in 2...iterations {
                if iteration.isMultiple(of: 1_024) { try Task.checkCancellation() }
                u = Data(HMAC<SHA256>.authenticationCode(for: u, using: passwordKey))
                let bytes = [UInt8](u)
                for index in result.indices { result[index] ^= bytes[index] }
            }
        }
        return SymmetricKey(data: Data(result))
    }

    private static func randomData(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return Data(bytes)
    }

    private static func prepareProtectedDirectory(_ url: URL) throws {
        do {
            try FileManager.default.createDirectory(
                at: url,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
        } catch {
            throw JournalBackupFailure.protectedFileFailure
        }
    }
}

private extension JSONEncoder {
    static var lifeBoardJournal: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

private extension JSONDecoder {
    static var lifeBoardJournal: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
