@preconcurrency import CoreData
import Foundation
import Security

struct FilesLeft: WipeLeftover, Equatable {
    let left: Int
}

/// Closes the stores and removes their files.
struct StoreFileEraser: Sendable {
    enum Failure: Error, Equatable {
        case notClosed
    }

    /// Removes every open store from `container` and, unless `keepsSynced`, all
    /// files either store wrote: the database, its journal files, and the
    /// hidden folder where Core Data puts photos.
    ///
    /// `keepsSynced` is for an iCloud copy that is not empty yet: that file has
    /// no records left, only the deletions still to send.
    static func erase(_ container: NSPersistentContainer, keepsSynced: Bool) throws {
        let coordinator = container.persistentStoreCoordinator
        var files: [URL] = []
        for store in coordinator.persistentStores {
            let isSynced = store.configurationName == "CloudSync"
            // An in-memory store has a made-up address: nothing there is ours.
            let url = store.type == NSSQLiteStoreType ? store.url : nil
            do {
                try coordinator.remove(store)
            } catch {
                throw Failure.notClosed
            }
            if let url, url.isFileURL, (keepsSynced && isSynced) == false { files.append(url) }
        }
        // A late save from a screen that is going away lands here and goes with
        // the container, instead of raising for want of a store.
        for configuration in ["CloudSync", "LocalOnly"] {
            _ = try? coordinator.addPersistentStore(type: .inMemory, configuration: configuration, at: URL(fileURLWithPath: "/dev/null/\(configuration)"))
        }
        let left = files.reduce(0) { $0 + removeFiles(ofStoreAt: $1) }
        guard left == 0 else { throw FilesLeft(left: left) }
    }

    /// Core Data names everything it writes after the store file.
    private static func removeFiles(ofStoreAt url: URL) -> Int {
        let folder = url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent
        guard stem.isEmpty == false else { return 0 }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix(stem) || $0.hasPrefix(".\(stem)") }.reduce(0) { left, name in
            let file = folder.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: file)
            return left + (FileManager.default.fileExists(atPath: file.path) ? 1 : 0)
        }
    }
}

/// One folder to empty.
struct SweepFolder: Sendable, Equatable {
    let url: URL
    /// Nil empties the folder. A list removes only these, for a folder other
    /// apps also use.
    var only: Set<String>?
    /// Names, or the start of names, to leave.
    var keeps: [String] = []
    /// False where the system keeps files of its own that will not go.
    var countsLeftovers = true

    /// Returns how many things would not go. Never says which.
    func sweep() -> Int {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(atPath: url.path) else { return 0 }
        return names.reduce(0) { left, name in
            if let only, only.contains(name) == false { return left }
            // The system's own files in our folders.
            if name.hasPrefix(".com.apple.") || name.hasPrefix("com.apple.") { return left }
            if keeps.contains(where: name.hasPrefix) { return left }
            let item = url.appendingPathComponent(name)
            do {
                try files.removeItem(at: item)
                return left
            } catch {
                return left + (countsLeftovers && files.fileExists(atPath: item.path) ? 1 : 0)
            }
        }
    }
}

/// Every folder this app writes to.
enum DeviceFolders {
    /// The chat database stays open for the life of the app, so its rows are
    /// deleted and its file is left.
    static let chatStore = "llm-chat-history.store"

    /// What LifeBoard puts in Application Support. A Mac app without a sandbox
    /// shares that folder with every other app, so there only these go.
    static let ownedNames: Set<String> = [
        "LifeBoard", "LifeBoardJournalTrash", "LifeBoardJournalDrafts", "LifeBoardJournalAudio",
        "LifeBoardJournalIndex", "LifeBoardReceipts", "LifeBoardNotificationReplies",
        "LifeBoardWatchCaptureRecovery", "EVACloud", "MLXLM",
        "llm-thread-context-attachments.json", "lifeboard-semantic-index-v1.bin"
    ]
    static let ownedCaches: Set<String> = ["EVACloudSpeech"]
    static let ownedTemporary: Set<String> = ["LifeBoardExport", "LifeBoardProtectedExports"]

    /// On iPhone and iPad always, on the Mac only when sandboxed.
    static var hasOwnContainer: Bool {
        #if targetEnvironment(macCatalyst)
        NSHomeDirectory().contains("/Library/Containers/")
        #else
        true
        #endif
    }

    static func live(keepsSyncedStore: Bool) -> [SweepFolder] {
        let files = FileManager.default
        let isOwn = hasOwnContainer
        let syncedStore = (PersistentStoreLocationService.cloudStoreFileName as NSString).deletingPathExtension
        let stores = keepsSyncedStore ? [syncedStore, ".\(syncedStore)"] : []

        var folders: [SweepFolder] = []
        if let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            folders.append(SweepFolder(url: support, only: isOwn ? nil : ownedNames, keeps: [chatStore, ".llm-chat-history"] + stores))
        }
        // Where the stores were before the app group, and where they are when
        // there is none.
        folders.append(SweepFolder(
            url: NSPersistentContainer.defaultDirectoryURL(),
            only: Set(PersistentStoreLocationService().allKnownCutoverStoreFileNames()),
            keeps: stores
        ))
        if let caches = files.urls(for: .cachesDirectory, in: .userDomainMask).first {
            folders.append(SweepFolder(url: caches, only: ownedCaches))
            if isOwn { folders.append(SweepFolder(url: caches, countsLeftovers: false)) }
        }
        folders.append(SweepFolder(url: files.temporaryDirectory, only: ownedTemporary))
        if isOwn {
            folders.append(SweepFolder(url: files.temporaryDirectory, countsLeftovers: false))
            if let documents = files.urls(for: .documentDirectory, in: .userDomainMask).first {
                folders.append(SweepFolder(url: documents))
            }
        }
        if let group = AppGroupConstants.containerURL {
            // Widget snapshots, waiting captures, quarantined stores.
            folders.append(SweepFolder(url: group, keeps: ["Library"] + stores))
            // Preferences are cleared as settings, not deleted under the system.
            folders.append(SweepFolder(url: group.appendingPathComponent("Library", isDirectory: true), keeps: ["Preferences"], countsLeftovers: false))
        }
        return folders
    }

    static func sweep(_ folders: [SweepFolder]) throws {
        let left = folders.reduce(0) { $0 + $1.sweep() }
        guard left == 0 else { throw FilesLeft(left: left) }
    }
}

/// Settings, by domain: the app's, the group's, and one per extra window.
enum PreferenceEraser {
    static func erase(domains: [String]) {
        domains.forEach(UserDefaults.standard.removePersistentDomain(forName:))
    }

    static func liveDomains() -> [String] {
        var domains = [AppGroupConstants.suiteName]
        if let app = Bundle.main.bundleIdentifier { domains.append(app) }
        let preferences = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Preferences", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: preferences?.path ?? "")) ?? []
        // See `FoundationCoordinator(secondaryWindowFor:)`.
        domains += files.filter { $0.hasPrefix("lifeboard.window.") }.map { ($0 as NSString).deletingPathExtension }
        return domains
    }
}

/// The Keychain items this app wrote, by the service each was saved under.
enum KeychainEraser {
    enum Failure: Error, Equatable { case status(OSStatus) }

    static var services: [String] {
        [
            EvaCloudKeychainNamespace.service,
            LLMSecureBlobStore.personalMemory.service,
            // `DefaultKnowledgeSecureNoteService`: keys of locked notes, synced
            // through iCloud Keychain, so they go from every device.
            "com.lifeboard.notes.secure-key.v1"
        ]
    }

    static func erase(_ services: [String] = services) throws {
        for service in services {
            var query: [CFString: Any] = [
                kSecClass: kSecClassGenericPassword,
                kSecAttrService: service,
                kSecAttrSynchronizable: kSecAttrSynchronizableAny
            ]
            try delete(query)
            #if targetEnvironment(macCatalyst)
            query[kSecUseDataProtectionKeychain] = true
            try delete(query)
            #endif
        }
    }

    private static func delete(_ query: [CFString: Any]) throws {
        // The Mac may delete one match at a time.
        for _ in 0..<1_000 {
            let status = SecItemDelete(query as CFDictionary)
            if status == errSecItemNotFound { return }
            guard status == errSecSuccess else { throw Failure.status(status) }
        }
    }
}
