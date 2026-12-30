@preconcurrency import CoreData
import Foundation

/// Writes "Export everything": one zip holding a folder of JSON files, the
/// journal's and notes' own files, and a README.
///
/// Nothing is sent anywhere and nothing about the contents is logged. The work
/// happens in a folder of its own under complete file protection, and that
/// folder goes on failure, on cancel and when the share sheet closes.
struct ExportArchiver: Sendable {
    enum Failure: Error {
        case emptyArchive
    }

    let container: NSPersistentContainer
    let workspace: URL
    /// Where the journal keeps its recordings.
    let recordings: URL
    /// The choices made in Settings, as key and value.
    let settings: @Sendable () -> [[String: Any]]

    func export(
        _ options: ExportOptions,
        now: Date = Date(),
        onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async throws -> ExportArchive {
        discardAll()
        let id = UUID()
        let job = workspace.appendingPathComponent(id.uuidString, isDirectory: true)
        do {
            let name = "LifeBoard " + now.formatted(.iso8601.year().month().day())
            let folder = job.appendingPathComponent(name, isDirectory: true)
            try Self.createFolder(folder)

            let kinds = ExportKind.allCases.filter { $0 != .journal || options.includesJournal }
            let context = container.newBackgroundContext()
            var counts: [ExportKind: Int] = [:]
            for (index, kind) in kinds.enumerated() {
                try Task.checkCancellation()
                counts[kind] = try await write(kind, to: folder, options: options, now: now, in: context)
                // The last tenth is the zip.
                await onProgress(0.9 * Double(index + 1) / Double(kinds.count))
            }
            try Self.write(Data(readme(counts: counts, options: options, now: now).utf8), to: folder.appendingPathComponent("README.txt"))

            try Task.checkCancellation()
            let archive = job.appendingPathComponent(name + ".zip", isDirectory: false)
            try Self.zip(folder, to: archive)
            try FileManager.default.removeItem(at: folder)
            try Task.checkCancellation()
            await onProgress(1)
            return ExportArchive(id: id, url: archive, counts: counts)
        } catch {
            try? FileManager.default.removeItem(at: job)
            throw error
        }
    }

    func discard(_ archive: ExportArchive) {
        try? FileManager.default.removeItem(at: archive.url.deletingLastPathComponent())
    }

    /// Also clears what a closed app left behind.
    func discardAll() {
        try? FileManager.default.removeItem(at: workspace)
    }

    // MARK: Files

    private func write(
        _ kind: ExportKind, to folder: URL, options: ExportOptions, now: Date, in context: NSManagedObjectContext
    ) async throws -> Int {
        if kind == .settings {
            let rows = settings()
            try Self.writeJSON(["settings": rows], exportedAt: now, to: folder.appendingPathComponent(kind.fileName))
            return rows.count
        }
        let recordings = recordings
        return try await context.perform {
            defer { context.reset() }
            let reader = ExportRecordReader(context: context)
            var names = SensitiveTrackerNames.none
            if options.includesSensitiveNames == false, [.trackers, .routines, .goals].contains(kind) {
                names = SensitiveTrackerNames(trackers: try reader.objects(ExportKind.trackers.sections[0]))
            }
            var lists: [String: Any] = [:]
            var count = 0
            for (index, section) in kind.sections.enumerated() {
                if kind == .journal && options.redactsJournal {
                    if section.entityName == "JournalDay" {
                        let days = try reader.objects(section)
                        count = days.count
                        lists[section.name] = days.map { reader.row($0, leavingOut: []).filter { $0.key == "day" } }
                    } else {
                        lists[section.name] = [[String: Any]]()
                    }
                    continue
                }
                let objects = try reader.objects(section)
                if index == 0 { count = objects.count }
                var rows: [[String: Any]] = []
                rows.reserveCapacity(objects.count)
                for object in objects {
                    try autoreleasepool {
                        var row = names.cleaned(reader.row(object, leavingOut: section.leavesOut), in: section, of: kind)
                        try Self.writeMedia(of: object, kind: kind, row: &row, folder: folder, recordings: recordings)
                        rows.append(row)
                        // Lets go of the photo or recording just written.
                        context.refresh(object, mergeChanges: false)
                    }
                }
                lists[section.name] = rows
            }
            try Self.writeJSON(lists, exportedAt: now, to: folder.appendingPathComponent(kind.fileName))
            return count
        }
    }

    /// Photos, recordings and note files go beside the JSON; the row says where.
    private static func writeMedia(
        of object: NSManagedObject, kind: ExportKind, row: inout [String: Any], folder: URL, recordings: URL
    ) throws {
        guard let entity = object.entity.name, let id = object.value(forKey: "id") as? UUID else { return }
        let payload: Data?
        let fileName: String
        switch entity {
        case "JournalMediaAttachment":
            if let stored = object.value(forKey: "payloadData") as? Data, stored.isEmpty == false {
                payload = stored
                fileName = "\(id.uuidString).\(fileExtension(of: stored))"
            } else if let path = object.value(forKey: "relativePath") as? String,
                      path.isEmpty == false, path == (path as NSString).lastPathComponent {
                payload = try? Data(contentsOf: recordings.appendingPathComponent(path))
                fileName = "\(id.uuidString).\((path as NSString).pathExtension)"
            } else {
                return
            }
        case "KnowledgeAttachment":
            payload = object.value(forKey: "payloadData") as? Data
            let given = ((object.value(forKey: "fileName") as? String ?? "") as NSString).lastPathComponent
            let safe = given.replacingOccurrences(of: "[/\\\\:]", with: "-", options: .regularExpression)
            fileName = safe.isEmpty ? id.uuidString : "\(id.uuidString) \(safe.suffix(80))"
        default:
            return
        }
        guard let payload, payload.isEmpty == false else {
            row["fileIsOnAnotherDevice"] = true
            return
        }
        let media = folder.appendingPathComponent("media/\(kind.rawValue)", isDirectory: true)
        try createFolder(media)
        try write(payload, to: media.appendingPathComponent(fileName))
        row["file"] = "media/\(kind.rawValue)/\(fileName)"
    }

    private static func fileExtension(of data: Data) -> String {
        let head = [UInt8](data.prefix(12))
        if head.starts(with: [0xFF, 0xD8]) { return "jpg" }
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if head.count == 12, Array(head[4..<8]) == Array("ftyp".utf8) {
            return Array(head[8..<11]) == Array("M4A".utf8) ? "m4a" : "heic"
        }
        return "bin"
    }

    /// The envelope and formatting of Track's own exports.
    private static func writeJSON(_ lists: [String: Any], exportedAt: Date, to url: URL) throws {
        var file = lists
        file["schemaVersion"] = 1
        file["exportedAt"] = exportedAt.formatted(.iso8601)
        guard JSONSerialization.isValidJSONObject(file) else { throw CocoaError(.propertyListWriteInvalid) }
        try write(JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted, .sortedKeys]), to: url)
    }

    private static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    private static func createFolder(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete]
        )
    }

    /// The system zips a folder it is asked to prepare for upload; nothing is
    /// uploaded. Its own copy goes when the block returns.
    private static func zip(_ folder: URL, to archive: URL) throws {
        var coordinationError: NSError?
        var copyError: (any Error)?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinationError) { zipped in
            do {
                try FileManager.default.copyItem(at: zipped, to: archive)
            } catch {
                copyError = error
            }
        }
        if let error = coordinationError ?? copyError { throw error }
        guard FileManager.default.fileExists(atPath: archive.path) else { throw Failure.emptyArchive }
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: archive.path)
    }

    // MARK: README

    private func readme(counts: [ExportKind: Int], options: ExportOptions, now: Date) -> String {
        let model = container.managedObjectModel
        var lines = [
            "LifeBoard export, \(now.formatted(.iso8601))",
            "Each file is JSON. Dates are UTC. A field with no value is left out.",
            ""
        ]
        for kind in ExportKind.allCases {
            guard let count = counts[kind] else { continue }
            lines.append("\(kind.fileName) (\(count))")
            if kind == .settings { lines.append("  settings: key, value") }
            for section in kind.sections {
                let fields = ExportRecordReader.fields(of: section, in: model).joined(separator: ", ")
                lines.append("  \(section.name): \(fields)")
            }
            lines.append("")
        }
        lines.append("Photos, recordings and note files are in media/. The field \"file\" names each one.")
        lines.append("\"fileIsOnAnotherDevice\" means the file was not on this device.")
        lines.append("")
        lines.append("Not included:")
        if options.includesJournal == false { lines.append("  The journal. It was locked.") }
        else if options.redactsJournal { lines.append("  Journal entries and media. Only dates are included.") }
        if options.includesSensitiveNames == false {
            lines.append("  Names, units, choices and notes of private trackers. Their entries are here.")
        }
        lines.append("  The contents of locked notes. Remove the lock to export one.")
        lines.append("  Eva chats and memory, note history, unsaved drafts, XP and Home layout.")
        return lines.joined(separator: "\n") + "\n"
    }
}

/// The choices in Settings an export carries. Named one by one, so a sign-in
/// or something the app keeps for itself never travels with them.
enum ExportSettings {
    static let standardKeys = [
        "lifeboard.notification.preferences.v2",
        "lifeboard.workspace.preferences.v1",
        "eva.provider.preference.v1",
        "lifeboard.track.waterUnit",
        ProductTelemetry.enabledKey
    ]
    static let sharedKeys = [
        FoundationPreferenceKey.comfortProfile,
        FoundationPreferenceKey.daypartSelection,
        FoundationPreferenceKey.renderingTier,
        FoundationPreferenceKey.fullMotion,
        JournalPrivacyPolicyPersistence.defaultsKey
    ]

    static func rows(standard: UserDefaults, shared: UserDefaults) -> [[String: Any]] {
        [(standard, standardKeys), (shared, sharedKeys)].flatMap { defaults, keys in
            keys.compactMap { key -> [String: Any]? in
                guard let stored = defaults.object(forKey: key),
                      let value = ExportRecordReader.json(stored) else { return nil }
                return ["key": key, "value": value]
            }
        }
    }
}
