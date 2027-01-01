import CoreData
import Foundation
import UIKit
import Observation
import os

/// What the Recovery screen can really do. A recovery with no operation here
/// gets no button.
struct RecoveryActions: Sendable {
    /// Rebuilds one search and returns how many records it now covers.
    typealias Operation = @Sendable () async throws -> Int

    let operations: [RecoveryStatus.Recovery: Operation]

    func canRun(_ recovery: RecoveryStatus.Recovery) -> Bool {
        operations[recovery] != nil
    }

    static let live = RecoveryActions(operations: [
        .rebuildJournalIndex: { try await SearchRecovery.rebuildJournal() },
        .rebuildNotesIndex: { try await SearchRecovery.rebuildNotes() }
    ])

    static func receipt(for recovery: RecoveryStatus.Recovery, count: Int) -> String {
        switch recovery {
        case .rebuildJournalIndex:
            count == 1
                ? String(localized: "Journal search rebuilt · 1 entry")
                : String(localized: "Journal search rebuilt · \(count) entries")
        case .rebuildNotesIndex:
            count == 1
                ? String(localized: "Notes search rebuilt · 1 note")
                : String(localized: "Notes search rebuilt · \(count) notes")
        case .rebuildHomeProjections:
            String(localized: "Home refreshed")
        }
    }

    static func failure(for recovery: RecoveryStatus.Recovery) -> String {
        switch recovery {
        case .rebuildJournalIndex: String(localized: "Couldn’t rebuild journal search.")
        case .rebuildNotesIndex: String(localized: "Couldn’t rebuild notes search.")
        case .rebuildHomeProjections: String(localized: "Couldn’t refresh Home.")
        }
    }
}

/// Runs one recovery at a time and holds what to say about it.
@MainActor
@Observable
final class RecoveryRunner {
    enum Phase: Equatable {
        case idle
        case running(RecoveryStatus.Recovery)
        case done(RecoveryStatus.Recovery, String)
        case failed(RecoveryStatus.Recovery, String)
    }

    private(set) var phase: Phase = .idle
    private(set) var checkingStorage = false
    private(set) var storageResult: String?

    /// Check both the volume and an uncached read from the current store.
    /// Only the persistence bootstrap can authorize writes to the workspace.
    func checkStorage() async {
        guard !isRunning else { return }
        checkingStorage = true
        storageResult = nil
        defer { checkingStorage = false }
        guard let delegate = UIApplication.shared.delegate as? AppDelegate,
              let container = delegate.persistentContainer,
              let url = container.persistentStoreCoordinator.persistentStores.compactMap({ $0.url }).first(where: { $0.isFileURL })
        else {
            storageResult = String(localized: "Workspace unavailable. Reopen LifeBoard and retry.")
            return
        }
        do {
            try await StorageVerification.probe(directory: url.deletingLastPathComponent())
            try await StorageVerification.readWorkspace(container.newBackgroundContext(), at: url)
            guard delegate.persistentContainer === container,
                  container.persistentStoreCoordinator.persistentStore(for: url) != nil else {
                storageResult = String(localized: "Workspace changed. Check again.")
                return
            }
            storageResult = AppDelegate.isWriteClosed
                ? String(localized: "Storage responded. This workspace is still read only.")
                : String(localized: "Storage responded. Retry your edit.")
        } catch {
            storageResult = String(localized: "Couldn’t verify storage. Check free space and retry.")
        }
    }
    private let actions: RecoveryActions

    init(actions: RecoveryActions) {
        self.actions = actions
    }

    var isRunning: Bool {
        if checkingStorage { return true }
        if case .running = phase { return true }
        return false
    }

    func canRun(_ recovery: RecoveryStatus.Recovery) -> Bool {
        actions.canRun(recovery)
    }

    /// True when the operation finished.
    @discardableResult
    func run(_ recovery: RecoveryStatus.Recovery) async -> Bool {
        guard isRunning == false, let operation = actions.operations[recovery] else { return false }
        phase = .running(recovery)
        do {
            let count = try await operation()
            phase = .done(recovery, RecoveryActions.receipt(for: recovery, count: count))
            return true
        } catch {
            phase = .failed(recovery, RecoveryActions.failure(for: recovery))
            return false
        }
    }
}

enum StorageVerification {
    /// Isolate this query from edited objects and from other attached stores.
    /// An empty workspace is a successful read. Never commit a diagnostic task.
    static func readWorkspace(_ context: NSManagedObjectContext, at url: URL) async throws {
        try await context.perform {
            guard let store = context.persistentStoreCoordinator?.persistentStore(for: url),
                  NSEntityDescription.entity(forEntityName: "TaskDefinition", in: context) != nil else {
                throw CocoaError(.fileReadUnknown)
            }
            let request = NSFetchRequest<NSManagedObjectID>(entityName: "TaskDefinition")
            request.resultType = .managedObjectIDResultType
            request.affectedStores = [store]
            request.fetchLimit = 1
            request.includesPendingChanges = false
            _ = try context.fetch(request)
        }
    }

    nonisolated static func probe(directory: URL) async throws {
        let file = directory.appendingPathComponent(".lifeboard-check-" + UUID().uuidString)
        let marker = Data(UUID().uuidString.utf8)
        try Task.checkCancellation()
        try marker.write(to: file, options: [.withoutOverwriting, .completeFileProtection])
        do {
            try Task.checkCancellation()
            guard try Data(contentsOf: file, options: [.uncached]) == marker else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try FileManager.default.removeItem(at: file)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }
}

/// Health and rebuilds of the two on-device searches, read from the same
/// index files Journal and Notes search.
enum SearchRecovery {
    enum Failure: Error {
        case repositoryUnavailable
    }

    static func status() async -> RecoveryStatus {
        async let journal = journalState()
        async let notes = notesState()
        let (journalIndex, notesIndex) = await (journal, notes)
        return RecoveryStatusService.live(
            journalIndexState: { isForced(.rebuildJournalIndex) ? .needsRebuild : journalIndex },
            notesIndexState: { isForced(.rebuildNotesIndex) ? .needsRebuild : notesIndex }
        ).status()
    }

    static func rebuildJournal() async throws -> Int {
        let entries = try await journalEntries()
        if V2FeatureFlags.journalParityV1Enabled {
            try await SemanticJournalDerivedIndexRepository(snapshotProvider: { entries })
                .rebuild(entries: entries)
        } else {
            try await LocalJournalDerivedIndexRepository().rebuild(entries: entries)
        }
        clearForced(.rebuildJournalIndex)
        return searchable(entries).count
    }

    static func rebuildNotes() async throws -> Int {
        guard let repository = LLMContextRepositoryFactory.phaseIIRepository else {
            throw Failure.repositoryUnavailable
        }
        let notes = searchable(try await repository.fetchKnowledgeNotes(search: nil, spaceID: nil))
        try await KnowledgeIndexingService(
            repository: repository,
            searchIndex: LocalKnowledgeSearchIndex()
        ).rebuild(notes)
        clearForced(.rebuildNotesIndex)
        return notes.count
    }

    // MARK: Testing

    /// Debug builds launched with this show both rebuild buttons until each
    /// has run once. The rebuild itself is the real one.
    static let forceArgument = "-LIFEBOARD_TEST_FORCE_SEARCH_REBUILD"

    #if DEBUG
    private static let forced = OSAllocatedUnfairLock<Set<RecoveryStatus.Recovery>>(
        initialState: ProcessInfo.processInfo.arguments.contains(forceArgument)
            ? [.rebuildJournalIndex, .rebuildNotesIndex] : []
    )
    #endif

    private static func isForced(_ recovery: RecoveryStatus.Recovery) -> Bool {
        #if DEBUG
        forced.withLock { $0.contains(recovery) }
        #else
        false
        #endif
    }

    private static func clearForced(_ recovery: RecoveryStatus.Recovery) {
        #if DEBUG
        forced.withLock { _ = $0.remove(recovery) }
        #endif
    }

    // MARK: State

    /// `nil` when the journal or its index cannot be read; the row is then left out.
    private static func journalState() async -> RecoveryStatusService.DerivedIndexState? {
        guard let entries = try? await journalEntries() else { return nil }
        let records = searchable(entries)
        guard records.isEmpty == false else { return .notApplicable }
        guard V2FeatureFlags.journalParityV1Enabled else {
            guard let index = try? LocalJournalDerivedIndexRepository() else { return nil }
            return RecoveryStatusService.classifyIndex(
                indexedItemCount: await index.indexedChunkCount(),
                sourceItemCount: records.count
            )
        }
        let index = SemanticMemoryIndexActor(storeURL: SemanticJournalDerivedIndexRepository.defaultStoreURL)
        guard (try? await index.load()) != nil else { return .needsRebuild }
        return await index.needsRebuild(records: records, forceRemoteReconcile: false) ? .needsRebuild : .ready
    }

    private static func notesState() async -> RecoveryStatusService.DerivedIndexState? {
        guard let repository = LLMContextRepositoryFactory.phaseIIRepository,
              let all = try? await repository.fetchKnowledgeNotes(search: nil, spaceID: nil),
              let index = try? LocalKnowledgeSearchIndex() else { return nil }
        let notes = searchable(all)
        guard let newest = notes.map(\.updatedAt).max() else { return .notApplicable }
        // The index reports its status only once something has opened it.
        guard (try? await index.search("a", limit: 1)) != nil,
              case .ready(let updatedAt?) = await index.status() else { return .needsRebuild }
        return newest > updatedAt ? .needsRebuild : .ready
    }

    // MARK: Source records

    private static func journalEntries() async throws -> [JournalEntrySnapshot] {
        guard let repository = LLMContextRepositoryFactory.phaseIIRepository else {
            throw Failure.repositoryUnavailable
        }
        return try await repository
            .fetchJournalDays(search: nil, starredOnly: false, mood: nil)
            .map(JournalEntrySnapshot.init(day:))
    }

    /// The entries the semantic index accepts, for comparing and counting only;
    /// the index applies its own exclusion gate when it ingests.
    private static func searchable(_ entries: [JournalEntrySnapshot]) -> [IndexableEntry] {
        entries.compactMap { entry in
            guard entry.aiExclusion.permitsSemanticIndexing else { return nil }
            let record = IndexableEntry(
                id: entry.id,
                date: entry.date,
                mood: entry.mood?.rawValue,
                text: entry.text,
                isStarred: entry.isStarred,
                updatedAt: entry.updatedAt
            )
            return record.text.isEmpty ? nil : record
        }
    }

    private static func searchable(_ notes: [KnowledgeNoteValue]) -> [KnowledgeNoteValue] {
        notes.filter { $0.resolvedLockPolicy == .unlocked && $0.resolvedState != .trashed }
    }
}
