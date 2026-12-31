import Foundation
import LifeBoardDomain
import Observation

/// One deleted day, or one deleted entry carried in a copy of its day.
struct JournalTrashItem: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let deletedAt: Date
    /// For an entry, only its own block and media. Photo bytes are never here:
    /// `JournalTrash.contents(of:)` reads them back from their files.
    let day: JournalDayValue
    /// Where the entry was in its day; `nil` for a whole day.
    let entryIndex: Int?

    var isEntry: Bool { entryIndex != nil }

    /// Whole days until it is gone, at least 1 while it is still here.
    func daysLeft(at now: Date) -> Int {
        max(1, Int((expiresAt.timeIntervalSince(now) / 86_400).rounded(.up)))
    }

    var expiresAt: Date { deletedAt.addingTimeInterval(JournalTrash.lifetime) }
}

/// Recently deleted: what was removed from the journal, kept on this device
/// for thirty days.
///
/// A folder per item: `item.json`, its photos and its recordings, all under
/// complete file protection and left out of device backups. Nothing here
/// syncs, is searched, or is read by Eva, and nothing is ever logged.
@MainActor
@Observable
final class JournalTrash {
    static let shared = JournalTrash()
    nonisolated static let lifetime: TimeInterval = 30 * 86_400

    /// Newest first.
    private(set) var items: [JournalTrashItem] = []
    /// Bumped by the "…" menu; the journal on screen opens the list.
    private(set) var listRequestID = 0
    /// The journal on screen says when it is open. Until then nothing here is
    /// counted, listed or restored from the list.
    var isUnlocked = false
    @ObservationIgnored private var restoring: Set<UUID> = []

    func beginRestore(_ id: UUID) -> Bool {
        items.contains { $0.id == id } && restoring.insert(id).inserted
    }

    func finishRestore(_ id: UUID) { restoring.remove(id) }

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let clock: @MainActor () -> Date
    @ObservationIgnored private var hasRead = false

    init(directory: URL? = nil, clock: @escaping @MainActor () -> Date = { Date() }) {
        self.directory = directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("LifeBoardJournalTrash", isDirectory: true)
        self.clock = clock
        readIfNeeded()
    }

    var now: Date { clock() }

    /// Recordings the journal's file sweep must leave alone.
    var audioPaths: Set<String> {
        items.reduce(into: Set<String>()) { $0.formUnion($1.day.audioRelativePaths) }
    }

    /// What the menu and the list may show: nothing while the journal is locked.
    var listedItems: [JournalTrashItem] { isUnlocked ? items : [] }

    func requestList() {
        guard isUnlocked else { return }
        listRequestID += 1
    }

    func item(_ id: UUID?) -> JournalTrashItem? { items.first { $0.id == id } }

    // MARK: Keeping

    /// Writes the item to disk; `nil` when it could not be kept, and then the
    /// journal must not delete it. Recordings follow with `takeRecordings`.
    func keep(_ day: JournalDayValue, entryIndex: Int? = nil) -> JournalTrashItem? {
        readIfNeeded()
        var stripped = day
        for index in stripped.media.indices { stripped.media[index].payload = nil }
        let item = JournalTrashItem(id: UUID(), deletedAt: now, day: stripped, entryIndex: entryIndex)
        do {
            try createFolder(for: item)
            for media in day.media {
                guard let payload = media.payload else { continue }
                try payload.write(to: photoURL(media, in: item), options: [.atomic, .completeFileProtection])
            }
            // Last, because a folder without it counts as never written.
            try JSONEncoder().encode(item).write(to: manifestURL(item.id), options: [.atomic, .completeFileProtection])
        } catch {
            try? FileManager.default.removeItem(at: folder(item.id))
            return nil
        }
        items.insert(item, at: 0)
        return item
    }

    /// Moves the item's recordings in. One that cannot move yet stays where it
    /// is, still protected by `audioPaths`, until `adoptRecordings`.
    func takeRecordings(of item: JournalTrashItem) {
        for path in item.day.audioRelativePaths {
            guard let live = try? JournalAudioFiles.url(relativePath: path) else { continue }
            _ = move(live, to: folder(item.id).appendingPathComponent(path))
        }
    }

    func adoptRecordings(excluding stored: Set<String>) {
        for item in items where item.day.audioRelativePaths.isDisjoint(with: stored) { takeRecordings(of: item) }
    }

    // MARK: Giving back

    /// The day as it was, photos included; `nil` when a photo cannot be read.
    func contents(of item: JournalTrashItem) -> JournalDayValue? {
        var day = item.day
        for index in day.media.indices {
            let url = photoURL(day.media[index], in: item)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            guard let payload = try? Data(contentsOf: url) else { return nil }
            day.media[index].payload = payload
        }
        return day
    }

    func returnRecordings(of item: JournalTrashItem) -> Bool {
        let files = FileManager.default
        for path in item.day.audioRelativePaths {
            guard let live = try? JournalAudioFiles.url(relativePath: path) else { return false }
            let kept = folder(item.id).appendingPathComponent(path)
            if files.fileExists(atPath: live.path) {
                // Never replace a live clip, even after an interrupted restore.
                if files.fileExists(atPath: kept.path),
                   !files.contentsEqual(atPath: kept.path, andPath: live.path) { return false }
                continue
            }
            guard files.fileExists(atPath: kept.path), move(kept, to: live),
                  files.fileExists(atPath: live.path) else { return false }
        }
        return true
    }

    // MARK: Ending

    /// Deletes the item for good. It stays listed when its files will not go.
    @discardableResult
    func remove(_ id: UUID) -> Bool {
        let folder = folder(id)
        try? FileManager.default.removeItem(at: folder)
        guard FileManager.default.fileExists(atPath: folder.path) == false else { return false }
        items.removeAll { $0.id == id }
        return true
    }

    @discardableResult
    func removeAll() -> Bool {
        items.map(\.id).reduce(true) { remove($1) && $0 }
    }

    /// For an app reset: every journal word this device keeps outside the
    /// journal itself, readable or not.
    static func eraseLocalCopies() {
        shared.erase()
        JournalDayDrafts().eraseAll()
    }

    func erase() {
        try? FileManager.default.removeItem(at: directory)
        items = []
    }

    /// Run at launch and whenever the journal or the list opens.
    func purgeExpired() {
        readIfNeeded()
        let now = self.now
        for item in items where item.expiresAt <= now { remove(item.id) }
    }

    // MARK: Files

    private func folder(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func manifestURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("item.json") }

    private func photoURL(_ media: JournalMediaValue, in item: JournalTrashItem) -> URL {
        folder(item.id).appendingPathComponent(media.id.uuidString).appendingPathExtension("photo")
    }

    private func createFolder(for item: JournalTrashItem) throws {
        try FileManager.default.createDirectory(
            at: folder(item.id),
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        // "On this iPhone": not in a device backup either.
        var root = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
    }

    /// `true` when nothing is left to move.
    private func move(_ source: URL, to destination: URL) -> Bool {
        let files = FileManager.default
        guard files.fileExists(atPath: source.path) else { return true }
        guard !files.fileExists(atPath: destination.path) else {
            return files.contentsEqual(atPath: source.path, andPath: destination.path)
        }
        try? files.moveItem(at: source, to: destination)
        // A moved file keeps its old protection, whatever that was.
        try? files.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: destination.path)
        return files.fileExists(atPath: source.path) == false
    }

    /// Nothing can be read while the device is locked, so a failed read is
    /// tried again later instead of counting as empty.
    private func readIfNeeded() {
        guard hasRead == false else { return }
        let files = FileManager.default
        guard files.fileExists(atPath: directory.path) else {
            hasRead = true
            return
        }
        guard let folders = try? files.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles]
        ) else { return }

        var found: [JournalTrashItem] = []
        for folder in folders {
            let manifest = folder.appendingPathComponent("item.json")
            guard files.fileExists(atPath: manifest.path) else {
                // Cut off while writing: its day was never deleted.
                try? files.removeItem(at: folder)
                continue
            }
            guard let data = try? Data(contentsOf: manifest) else { return }
            if let item = try? JSONDecoder().decode(JournalTrashItem.self, from: data) {
                found.append(item)
            } else if let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate,
                      created.addingTimeInterval(Self.lifetime) <= now {
                // Unreadable words still end after thirty days.
                try? files.removeItem(at: folder)
            }
        }
        items = found.sorted { $0.deletedAt > $1.deletedAt }
        hasRead = true
    }
}
