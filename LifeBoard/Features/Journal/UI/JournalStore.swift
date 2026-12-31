import AVFAudio
import CoreSpotlight
import Foundation
import LifeBoardDomain
import LocalAuthentication
import LifeBoardPersistence
import Observation
import PhotosUI
import Speech
import SwiftUI
import LifeBoardTranscription
import UIKit
import UniformTypeIdentifiers
import LifeBoardContracts

@MainActor
@Observable
final class JournalStore {
    enum Section: String, CaseIterable, Identifiable {
        case today = "Today", library = "Library", calendar = "Calendar", gallery = "Gallery", insights = "Insights"
        var id: String { rawValue }

        /// What the lens is called. The raw value stays the accessibility
        /// identifier; the Insights lens reads "Patterns" because the app
        /// already has an Insights root.
        var title: String {
            switch self {
            case .today: return String(localized: "Today")
            case .library: return String(localized: "Library")
            case .calendar: return String(localized: "Calendar")
            case .gallery: return String(localized: "Gallery")
            case .insights: return String(localized: "Patterns")
            }
        }
    }

    private(set) var today: JournalDayValue?
    private(set) var days: [JournalDayValue] = []
    private(set) var allDays: [JournalDayValue] = []
    private(set) var draft: JournalDraftValue?
    private(set) var isLoading = false
    private var reading = UUID()
    private(set) var searchState: JournalSearchState = .idle
    var reflectionReports: [WeeklyReflectionReport] = []
    var selectedReflectionID: UUID?
    var reflectionSourceSelection: Set<UUID> = []
    var exportPhase: AsyncActionPhase<JournalExportReceipt> = .idle
    private(set) var backupPhase: AsyncActionPhase<JournalBackupReceipt> = .idle
    private(set) var importPhase: AsyncActionPhase<JournalImportReceipt> = .idle
    private(set) var watchRecoveryRecords: [WatchCaptureRecoveryRecord] = []
    private(set) var proactiveInsights: [ReflectionInsight] = []
    private(set) var savedProactiveInsights: [ReflectionInsight] = []
    var section: Section = .today
    private var searchGeneration = UUID()
    private var searchAllowed = true

    func setSearchAccess(_ unlocked: Bool) {
        guard unlocked != searchAllowed else { return }
        searchAllowed = unlocked
        searchGeneration = UUID()
        searchState = .idle
        if !unlocked {
            dismissPreview()
            searchText = ""
            days = []
        } else {
            applyVisibleDays()
        }
    }

    var searchText = "" {
        didSet {
            if oldValue != searchText { searchGeneration = UUID() }
        }
    }
    var starredOnly = false
    var moodFilter: JournalMood?
    var whenFilter: JournalWhenFilter = .anyTime
    var errorMessage: String?
    /// What "Try again" on the error alert does; nil when retrying cannot help.
    var errorRetry: (@MainActor () async -> Void)?
    /// The week's reflection as it would read now, rebuilt when the days or
    /// saved versions change rather than on every render of the lens.
    private(set) var reflectionPreview: WeeklyReflectionReport?
    var reflectionPreviewWeek = Date()

    var hasActiveFilters: Bool { starredOnly || moodFilter != nil || whenFilter != .anyTime }

    func clearFilters() {
        starredOnly = false
        moodFilter = nil
        whenFilter = .anyTime
        applyVisibleDays()
    }

    /// Plain words for the alert, and what "Try again" does.
    func reportProblem(_ message: String, retry: (@MainActor () async -> Void)? = nil) {
        errorRetry = retry
        errorMessage = message
    }

    let repository: any PhaseIIRepository
    @ObservationIgnored var trash: JournalTrash = .shared
    @ObservationIgnored var dayDrafts = JournalDayDrafts()
    private let spotlight: any JournalSpotlightCleaning
    private let derivedIndex: (any JournalDerivedIndexRepository)?
    private let derivedPipeline: JournalDerivedPipelineCoordinator?
    let reflectionRepository: (any WeeklyReflectionHistoryRepository)?
    let exportService: (any JournalExporting)?
    private let backupService: (any JournalBackupServicing)?
    private let proactiveRepository: LocalProactiveReflectionRepository?
    private var proactiveFeedback: [String: ReflectionCardFeedback] = [:]
    private var proactiveFollowUps: [DecisionFollowUpState] = []
    private var hasBuiltDerivedIndex = false
    private var reflectionInvalidationTask: Task<Void, Never>?
    var exportTask: Task<Void, Never>?
    var lastExportFormat: JournalExportFormat?
    var lastExportIncludedSensitiveFields = false

    init(
        repository: any PhaseIIRepository,
        derivedIndex: (any JournalDerivedIndexRepository)? = nil,
        derivedPipeline: JournalDerivedPipelineCoordinator? = nil,
        spotlight: any JournalSpotlightCleaning = JournalSpotlightIndexer(),
        reflectionRepository: (any WeeklyReflectionHistoryRepository)? = nil,
        exportService: (any JournalExporting)? = nil,
        backupService: (any JournalBackupServicing)? = nil,
        proactiveRepository: LocalProactiveReflectionRepository? = nil,
        initialSection: Section = .today
    ) {
        self.repository = repository
        self.spotlight = spotlight
        section = initialSection
        if let derivedIndex {
            self.derivedIndex = derivedIndex
            self.derivedPipeline = derivedPipeline
        } else if V2FeatureFlags.journalParityV1Enabled {
            // Phase V: hybrid semantic + lexical search via SemanticMemoryKit.
            // Local-only sidecar; excluded entries are never ingested.
            let semanticIndex = SemanticJournalDerivedIndexRepository(
                snapshotProvider: { [repository] in
                    try await repository
                        .fetchJournalDays(search: nil, starredOnly: false, mood: nil)
                        .map(JournalEntrySnapshot.init(day:))
                }
            )
            self.derivedIndex = semanticIndex
            self.derivedPipeline = (repository as? CoreDataLifeBoardPhaseIIRepository)?
                .makeJournalDerivedPipeline(
                    derivedIndex: semanticIndex,
                    invalidateReflections: { changed in
                        await JournalProjectionInvalidationService.shared
                            .broadcast(.reflectionsInvalidated(changed))
                    },
                    invalidateHomeAndEvidence: {
                        await JournalProjectionInvalidationService.shared
                            .broadcast(.projectionsInvalidated)
                    }
                )
        } else {
            do {
                self.derivedIndex = try LocalJournalDerivedIndexRepository()
                self.derivedPipeline = derivedPipeline
            } catch {
                self.derivedIndex = nil
                self.derivedPipeline = nil
                searchState = .unavailable(String(localized: "Showing exact matches only."))
            }
        }
        if let reflectionRepository {
            self.reflectionRepository = reflectionRepository
        } else {
            self.reflectionRepository = try? LocalWeeklyReflectionHistoryRepository()
        }
        if let exportService {
            self.exportService = exportService
        } else {
            self.exportService = try? LocalJournalExportService()
        }
        if let backupService {
            self.backupService = backupService
        } else {
            self.backupService = try? LocalJournalBackupService()
        }
        if let proactiveRepository {
            self.proactiveRepository = proactiveRepository
        } else {
            self.proactiveRepository = try? LocalProactiveReflectionRepository()
        }
    }

    func load() async {
        observeReflectionInvalidationIfNeeded()
        let request = UUID()
        reading = request
        isLoading = true
        defer { if request == reading { isLoading = false } }
        do {
            let readAt = Date()
            async let todayValue = repository.fetchJournalDay(containing: readAt)
            async let draftValue = repository.fetchJournalDraft(dayID: nil)
            let (fetchedToday, fetchedDraft) = try await (todayValue, draftValue)
            guard request == reading, !Task.isCancelled else { return }
            // Today's entry and draft need no full-library walk. Never reassign
            // either after the person has started typing into this first frame.
            today = fetchedToday.map { JournalMediaReconciler.reconcile($0).day }
            draft = fetchedDraft
            let fetchedDays = try await repository.fetchJournalDays(search: nil, starredOnly: false, mood: nil)
            guard request == reading, !Task.isCancelled else { return }
            // Repair and compare every day off the main actor: the walk
            // touches each day's blocks and media (photo payloads included)
            // and used to stall the first frame of the Journal.
            let repairs = await Task.detached(priority: .userInitiated) {
                fetchedDays.map { value -> (day: JournalDayValue, changed: Bool, removedAudio: [String]) in
                    let reconciliation = JournalMediaReconciler.reconcile(value)
                    let changed = reconciliation.day != value
                    let removedAudio = changed
                        ? reconciliation.removedMedia.compactMap { $0.kind == .audio ? $0.relativePath : nil }
                        : []
                    return (reconciliation.day, changed, removedAudio)
                }
            }.value
            var repairedDays: [JournalDayValue] = []
            repairedDays.reserveCapacity(repairs.count)
            var removedAudioPaths: [String] = []
            for repair in repairs {
                guard request == reading, !Task.isCancelled else { return }
                if repair.changed {
                    try await repository.saveJournalDay(repair.day)
                    removedAudioPaths += repair.removedAudio
                }
                repairedDays.append(repair.day)
            }
            guard request == reading, !Task.isCancelled else { return }
            allDays = repairedDays
            let retainedAudioPaths = Set(
                repairedDays.flatMap(\.media).compactMap { $0.kind == .audio ? $0.relativePath : nil }
                + (fetchedDraft?.audioRelativePaths ?? [])
            ).union(trash.audioPaths)
            // File cleanup enumerates the protected audio directory; it never
            // needs the main actor.
            let audioToRemove = removedAudioPaths
            Task.detached(priority: .utility) {
                for path in audioToRemove { try? JournalAudioFiles.delete(relativePath: path) }
                try? JournalAudioFiles.deleteOrphans(retaining: retainedAudioPaths, readAt: readAt)
            }
            applyVisibleDays()
            if reflectionPreview != nil || section == .insights { refreshReflectionPreview() }
            if !hasBuiltDerivedIndex { await rebuildDerivedIndex() }
            await refreshProactiveReflections()
            await loadWatchRecovery()
        } catch is CancellationError {
            return
        } catch {
            reportProblem(String(localized: "Couldn’t open your journal. Nothing was lost.")) { [weak self] in
                await self?.load()
            }
        }
    }

    /// Rebuilds the week's preview report. Called when the lens opens and
    /// when the days or saved versions change, never from a view body.
    func refreshReflectionPreview() {
        reflectionPreview = WeeklyReflectionService.makeReport(
            entries: allDays.map(JournalEntrySnapshot.init(day:)),
            weekContaining: reflectionPreviewWeek,
            previousVersions: reflectionReports
        )
    }

    func loadWatchRecovery() async {
        #if canImport(WatchConnectivity) && os(iOS)
        watchRecoveryRecords = await WatchConnectivityCoordinator.shared.journalRecoveryRecords()
        #endif
    }

    func retryWatchRecovery() async {
        #if canImport(WatchConnectivity) && os(iOS)
        await WatchConnectivityCoordinator.shared.retryJournalRecovery()
        try? await Task.sleep(for: .milliseconds(220))
        await loadWatchRecovery()
        #endif
    }

    func discardWatchRecoveryRecord(id: UUID) async {
        #if canImport(WatchConnectivity) && os(iOS)
        await WatchConnectivityCoordinator.shared.discardJournalRecoveryRecord(id: id)
        await loadWatchRecovery()
        #endif
    }

    func refreshProactiveReflections(now: Date = Date()) async {
        do {
            if let proactiveRepository {
                let state = try await proactiveRepository.load()
                proactiveFeedback = state.feedback
                proactiveFollowUps = state.followUps
            }
            let snapshots = allDays
                .filter { $0.aiExclusion.permitsReflection }
                .map {
                    ReflectionEntrySnapshot(
                        id: $0.id,
                        date: $0.day,
                        updatedAt: $0.updatedAt,
                        mood: $0.latestMood?.rawValue,
                        text: $0.displayText
                    )
                }
            let result = ProactiveReflectionAnalyzer.analyze(
                entries: snapshots,
                existingFollowUps: proactiveFollowUps,
                now: now
            )
            proactiveFollowUps = result.followUpStates
            savedProactiveInsights = result.insights.filter { proactiveFeedback[$0.feedbackKey]?.saved == true }
            let eligible = result.insights.filter { insight in
                let feedback = proactiveFeedback[insight.feedbackKey]
                return feedback?.saved != true
                    && feedback?.isDismissed != true
                    && feedback?.isSnoozed(now: now) != true
            }
            let candidates = eligible.map { insight in
                let usefulProbability: Double
                switch insight.confidence {
                case .low: usefulProbability = 0.65
                case .medium: usefulProbability = 0.78
                case .high: usefulProbability = 0.9
                }
                return EvaProactiveCandidate(
                    kind: insight.kind.rawValue,
                    insight: insight.asUnifiedInsight(),
                    usefulProbability: usefulProbability
                )
            }
            let admittedIDs = Set(await EvaProactiveCoordinator.shared.admitted(candidates, now: now).map(\.insight.id))
            proactiveInsights = eligible.filter { admittedIDs.contains($0.id) }
            try await persistProactiveState()
        } catch is CancellationError {
            return
        } catch {
            // Reflection is derived and optional; primary Journal loading must
            // remain successful when protected data is temporarily unavailable.
            proactiveInsights = []
            savedProactiveInsights = []
        }
    }

    func toggleSaved(_ insight: ReflectionInsight) async {
        var feedback = proactiveFeedback[insight.feedbackKey]
            ?? ReflectionCardFeedback(insightID: insight.feedbackKey)
        feedback.saved.toggle()
        feedback.updatedAt = Date()
        proactiveFeedback[insight.feedbackKey] = feedback
        try? await persistProactiveState()
        await refreshProactiveReflections()
    }

    func snooze(_ insight: ReflectionInsight, until: Date) async {
        var feedback = proactiveFeedback[insight.feedbackKey]
            ?? ReflectionCardFeedback(insightID: insight.feedbackKey)
        feedback.snoozedUntil = until
        feedback.dismissedAt = nil
        feedback.updatedAt = Date()
        proactiveFeedback[insight.feedbackKey] = feedback
        try? await persistProactiveState()
        await refreshProactiveReflections()
    }

    func dismiss(_ insight: ReflectionInsight) async {
        var feedback = proactiveFeedback[insight.feedbackKey]
            ?? ReflectionCardFeedback(insightID: insight.feedbackKey)
        feedback.dismissedAt = Date()
        feedback.snoozedUntil = nil
        feedback.updatedAt = Date()
        proactiveFeedback[insight.feedbackKey] = feedback
        await EvaProactiveCoordinator.shared.dismiss(.init(
            kind: insight.kind.rawValue,
            insight: insight.asUnifiedInsight(),
            usefulProbability: 1
        ))
        try? await persistProactiveState()
        await refreshProactiveReflections()
    }

    func isSaved(_ insight: ReflectionInsight) -> Bool {
        proactiveFeedback[insight.feedbackKey]?.saved == true
    }

    private func persistProactiveState() async throws {
        guard let proactiveRepository else { return }
        try await proactiveRepository.save(.init(
            feedback: proactiveFeedback,
            followUps: proactiveFollowUps
        ))
    }

    var selectedReflection: WeeklyReflectionReport? {
        if let selectedReflectionID,
           let selected = reflectionReports.first(where: { $0.id == selectedReflectionID }) {
            return selected
        }
        return reflectionReports.first
    }

    /// Reflection reports derive from journal entries. When the derived
    /// pipeline invalidates entries that feed loaded reports, refresh them so
    /// stale summaries never linger behind an edited or deleted entry.
    private func observeReflectionInvalidationIfNeeded() {
        guard reflectionInvalidationTask == nil else { return }
        reflectionInvalidationTask = Task { [weak self] in
            let updates = await JournalProjectionInvalidationService.shared.updates()
            for await event in updates {
                guard case .reflectionsInvalidated = event else { continue }
                guard let self else { return }
                guard self.reflectionReports.isEmpty == false else { continue }
                await self.loadReflections(weekContaining: Date())
            }
        }
    }

    func createEncryptedBackup(passphrase: String) async {
        guard let backupService else {
            backupPhase = .recoverableFailure(.init(message: String(localized: "Backups aren’t available on this device."), recovery: .retry))
            return
        }
        backupPhase = .running(progress: nil)
        do {
            let allReports = try await reflectionRepository?.reports(weekContaining: nil) ?? []
            let receipt = try await backupService.createBackup(
                days: allDays,
                reflections: allReports,
                passphrase: passphrase
            )
            try Task.checkCancellation()
            backupPhase = .success(receipt: receipt)
        } catch is CancellationError {
            backupPhase = .cancelled
        } catch {
            backupPhase = .recoverableFailure(.init(message: String(localized: "Couldn’t create backup. Check free space and try again."), recovery: .retry))
        }
    }

    struct ImportPreview {
        let archive: JournalBackupArchive
        let newDays: [JournalDayValue]
        let conflicts: [JournalDayValue]
        let localVersions: [UUID: JournalDayValue]
        let duplicateCount: Int
        let additionalDays: [JournalDayValue]
        let additionalAudio: [UUID: Data]
        var resume: JournalImportResume

        init(archive: JournalBackupArchive, existing: [JournalDayValue],
             resume saved: JournalImportResume = .init(archiveKey: "")) {
            self.archive = archive
            let local = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let dates = Dictionary(existing.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
            var resume = saved
            var fresh = [JournalDayValue]()
            var conflicting = [JournalDayValue]()
            var originals = [UUID: JournalDayValue]()
            var extraDays = [JournalDayValue]()
            var extraAudio = [UUID: Data]()
            for day in archive.days {
                if let copy = saved.copies[day.id], local[copy] != nil { continue }
                guard let original = local[day.id] ?? dates[day.day] else {
                    fresh.append(day)
                    continue
                }
                guard !Self.sameVersion(original, day, resume: saved) else { continue }
                conflicting.append(day)
                originals[day.id] = original
                var copy = day
                copy.id = resume.copyID(for: day.id)
                var mediaIDs = [UUID: UUID]()
                for index in copy.media.indices {
                    let old = copy.media[index].id
                    let replacement = resume.copyID(for: old)
                    mediaIDs[old] = replacement
                    copy.media[index].id = replacement
                    copy.media[index].dayID = copy.id
                    extraAudio[replacement] = archive.audioPayloads[old]
                }
                for index in copy.blocks.indices {
                    let mediaID = copy.blocks[index].mediaID
                    copy.blocks[index].id = resume.copyID(for: copy.blocks[index].id)
                    copy.blocks[index].dayID = copy.id
                    copy.blocks[index].mediaID = mediaID.flatMap { mediaIDs[$0] }
                }
                extraDays.append(copy)
            }
            newDays = fresh
            conflicts = conflicting
            localVersions = originals
            duplicateCount = archive.days.count - fresh.count - conflicting.count
            additionalDays = extraDays
            additionalAudio = extraAudio
            resume.keepBoth.formIntersection(conflicting.map(\.id))
            for day in fresh + extraDays {
                for media in day.media where media.kind == .audio && resume.audioNames[media.id] == nil {
                    resume.audioNames[media.id] = UUID()
                }
            }
            self.resume = resume
        }

        private static func sameVersion(_ local: JournalDayValue, _ incoming: JournalDayValue,
                                        resume: JournalImportResume) -> Bool {
            guard local.id == incoming.id else { return false }
            // Archives have whole-second dates and the protected recording receives
            // a new local name. Neither difference alone is a second journal entry.
            var value = local
            for index in value.media.indices where value.media[index].kind == .audio {
                let id = value.media[index].id
                if let name = resume.audioNames[id], value.media[index].relativePath == name.uuidString + ".m4a" {
                    value.media[index].relativePath = incoming.media.first(where: { $0.id == id })?.relativePath
                }
            }
            if value == incoming { return true }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = .sortedKeys
            guard let left = try? encoder.encode(value), let right = try? encoder.encode(incoming) else { return false }
            return left == right
        }

        var count: Int { newDays.count + resume.keepBoth.count }

        var accepted: JournalBackupArchive {
            var accepted = archive
            accepted.days = newDays
            for (source, copy) in zip(conflicts, additionalDays) where resume.keepBoth.contains(source.id) {
                accepted.days.append(copy)
                for audio in copy.media where audio.kind == .audio {
                    accepted.audioPayloads[audio.id] = additionalAudio[audio.id]
                }
            }
            return accepted
        }
    }

    private(set) var importPreview: ImportPreview?
    private var importGeneration = UUID()

    func setKeepBoth(_ both: Bool, for id: UUID) {
        guard importPreview?.conflicts.contains(where: { $0.id == id }) == true else { return }
        if case .running = importPhase { return }
        if both { importPreview?.resume.keepBoth.insert(id) }
        else { importPreview?.resume.keepBoth.remove(id) }
    }

    func dismissPreview() {
        importGeneration = UUID()
        importPreview = nil
        importPhase = .idle
    }

    func inspectImport(fileURL: URL, passphrase: String) async {
        guard searchAllowed, let service = backupService as? LocalJournalBackupService else { return }
        if case .running = importPhase { return }
        dismissPreview()
        let token = importGeneration
        importPhase = .running(progress: nil)
        do {
            let review = try await service.inspectForReview(from: fileURL, passphrase: passphrase)
            try Task.checkCancellation()
            guard token == importGeneration, searchAllowed else { return }
            let existing = try await repository.fetchJournalDays(search: nil, starredOnly: false, mood: nil)
            try Task.checkCancellation()
            guard token == importGeneration, searchAllowed else { return }
            importPreview = ImportPreview(archive: review.archive, existing: existing, resume: review.resume)
            importPhase = .idle
        } catch is CancellationError {
            if token == importGeneration { dismissPreview() }
        } catch {
            guard token == importGeneration else { return }
            importPhase = .recoverableFailure(.init(message: String(localized: "Check the file and passphrase."), recovery: .retry))
        }
    }

    /// Commit only the bytes reviewed. The original document may have changed.
    func commitPreview() async {
        guard searchAllowed, let preview = importPreview,
              let service = backupService as? LocalJournalBackupService,
              let reflectionRepository,
              let applier = repository as? any JournalBackupImportApplying else { return }
        if case .running = importPhase { return }
        let token = importGeneration
        importPhase = .running(progress: nil)
        do {
            let existing = try await repository.fetchJournalDays(search: nil, starredOnly: false, mood: nil)
            try Task.checkCancellation()
            guard token == importGeneration, searchAllowed else { return }
            let latest = ImportPreview(archive: preview.archive, existing: existing, resume: preview.resume)
            guard latest.localVersions == preview.localVersions,
                  latest.newDays.map(\.id) == preview.newDays.map(\.id) else {
                importPreview = latest
                importPhase = .recoverableFailure(.init(message: String(localized: "Journal changed. Review the updated dates."), recovery: .retry))
                return
            }
            var receipt = try await service.applyInspected(
                preview.accepted, duplicatePolicy: .keepExisting, applyingTo: applier,
                reflectionRepository: reflectionRepository, resume: preview.resume
            )
            guard token == importGeneration, searchAllowed else { return }
            let taken = Set(preview.newDays.map(\.id)).union(preview.resume.keepBoth)
            receipt.skippedDayIDs += preview.archive.days.map(\.id).filter { !taken.contains($0) }
            importPreview = nil
            importPhase = .success(receipt: receipt)
            await load()
        } catch is CancellationError {
            if token == importGeneration { dismissPreview() }
        } catch {
            guard token == importGeneration else { return }
            importPhase = .recoverableFailure(.init(message: String(localized: "Couldn’t finish this import. Retry with the same backup."), recovery: .retry))
        }
    }

    func importEncryptedBackup(
        fileURL: URL,
        passphrase: String,
        duplicatePolicy: JournalBackupDuplicatePolicy
    ) async {
        guard let backupService,
              let reflectionRepository,
              let applier = repository as? any JournalBackupImportApplying else {
            importPhase = .recoverableFailure(.init(message: String(localized: "Import isn’t available on this device."), recovery: .retry))
            return
        }
        importPhase = .running(progress: nil)
        do {
            let receipt = try await backupService.restoreBackup(
                from: fileURL,
                passphrase: passphrase,
                duplicatePolicy: duplicatePolicy,
                applyingTo: applier,
                reflectionRepository: reflectionRepository
            )
            try Task.checkCancellation()
            importPhase = .success(receipt: receipt)
            await load()
        } catch is CancellationError {
            importPhase = .cancelled
        } catch {
            importPhase = .recoverableFailure(.init(message: String(localized: "Couldn’t import backup. Check the passphrase and file."), recovery: .retry))
        }
    }

    func resetBackupPhases() {
        dismissPreview()
        backupPhase = .idle
        importPhase = .idle
    }

    func applyVisibleDays() {
        guard searchAllowed else { days = []; return }
        var filtered = allDays.filter { day in
            (!starredOnly || day.isStarred) && (moodFilter == nil || day.latestMood == moodFilter)
                && whenFilter.contains(day.day)
        }
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            switch searchState {
            case .ready(let references):
                let rank = Dictionary(references.enumerated().map { ($0.element.entryID, $0.offset) }, uniquingKeysWith: min)
                filtered = filtered.filter { rank[$0.id] != nil }.sorted { (rank[$0.id] ?? .max) < (rank[$1.id] ?? .max) }
            case .unavailable, .failed:
                filtered = filtered.filter { $0.displayText.localizedCaseInsensitiveContains(trimmed) }
            case .idle, .searching, .building:
                break
            }
        }
        days = filtered
    }

    func search() async {
        guard searchAllowed else { return }
        let token = UUID()
        searchGeneration = token
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchState = .idle
            applyVisibleDays()
            return
        }
        guard let derivedIndex else {
            searchState = .unavailable(String(localized: "Showing exact matches only."))
            applyVisibleDays()
            return
        }
        searchState = .searching
        do {
            let references = try await derivedIndex.search(query: trimmed, limit: 40)
            try Task.checkCancellation()
            guard searchAllowed, token == searchGeneration else { return }
            searchState = .ready(references)
            applyVisibleDays()
        } catch is CancellationError {
            return
        } catch {
            guard searchAllowed, token == searchGeneration, !Task.isCancelled else { return }
            searchState = .failed(String(localized: "Couldn’t finish search. Showing exact matches."))
            applyVisibleDays()
        }
    }

    private func rebuildDerivedIndex() async {
        guard let derivedIndex else { return }
        let token = searchGeneration
        searchState = .building(progress: 0, message: String(localized: "Preparing search…"))
        do {
            if let derivedPipeline {
                try await derivedPipeline.reconcileAll()
            } else {
                try await derivedIndex.rebuild(entries: allDays.map(JournalEntrySnapshot.init(day:)))
            }
            hasBuiltDerivedIndex = true
            guard token == searchGeneration, searchAllowed else { return }
            searchState = .idle
        } catch is CancellationError {
            guard token == searchGeneration else { return }
            searchState = .idle
        } catch {
            guard token == searchGeneration, searchAllowed else { return }
            searchState = .unavailable(String(localized: "Showing exact matches only."))
        }
    }

    /// What was written, so its receipt can take it back; `nil` when the
    /// entry did not reach disk.
    @discardableResult
    func appendText(_ text: String, promptID: String? = nil) async -> JournalTextEntry? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let revision = draft
        let current = today.flatMap { Calendar.current.isDateInToday($0.day) ? $0 : nil }
        var day = current ?? JournalDayValue(day: Date())
        let entry = JournalTextEntry(dayID: day.id, blockID: UUID(), createdDay: current == nil)
        day.blocks.append(.init(id: entry.blockID, dayID: day.id, kind: .text, text: trimmed, promptID: promptID, ordinal: day.blocks.count))
        day.updatedAt = Date()
        guard await commitText(day, clearing: revision) else { return nil }
        return entry
    }

    func commitText(_ day: JournalDayValue, clearing revision: JournalDraftValue?) async -> Bool {
        do {
            try await repository.saveJournalText(day, clearing: revision)
            await refreshAfterWriting(day)
            return true
        } catch {
            // Keep the draft on the page. Retry must use the current words.
            reportProblem(String(localized: "Couldn’t save entry. Try again."))
            return false
        }
    }

    func saveDraftText(
        _ text: String, promptID: String?, editPosition: Int? = nil, for date: Date? = nil
    ) async {
        let now = Date()
        let page = date ?? draft?.day ?? now
        let destination = today.flatMap { Calendar.current.isDate($0.day, inSameDayAs: page) ? $0 : nil }
        let value = JournalDraftValue(
            id: draft?.id ?? UUID(),
            dayID: draft?.dayID ?? destination?.id ?? UUID(),
            day: Calendar.current.startOfDay(for: page),
            text: text,
            mood: draft?.mood,
            energy: draft?.energy,
            photoPayloads: draft?.photoPayloads ?? [],
            audioRelativePaths: draft?.audioRelativePaths ?? [],
            promptID: promptID,
            editPosition: editPosition,
            updatedAt: now
        )
        do {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let draft { try await repository.deleteJournalDraft(id: draft.id) }
                draft = nil
            } else {
                try await repository.saveJournalDraft(value)
                draft = value
            }
        } catch {
            reportProblem(String(localized: "Couldn’t save draft. Keep this open and try again."))
        }
    }

    func clearDraft() async {
        guard let draft else { return }
        do {
            try await repository.deleteJournalDraft(id: draft.id)
            if self.draft == draft { self.draft = nil }
        } catch {
            reportProblem(String(localized: "Couldn’t clear the old draft. Your entry was saved."))
        }
    }

    private var savingMood = false
    private var lastMoodSubmission: (id: UUID, receipt: MoodEntry)?

    /// What a mood check-in wrote, so its receipt can take it back.
    struct MoodEntry: Equatable {
        let dayID: UUID
        let blockID: UUID
        let checkInID: UUID
        let previousRepresentativeCheckInID: UUID?
    }

    /// `nil` when the check-in did not reach disk; the caller's haptic and
    /// receipt wait for this answer.
    @discardableResult
    func appendMood(_ mood: JournalMood, energy: Int?, reasons: [String] = [], feeling: FolioFeeling? = nil,
                    submissionID: UUID = UUID()) async -> MoodEntry? {
        guard searchAllowed, !savingMood else { return nil }
        if let lastMoodSubmission, lastMoodSubmission.id == submissionID {
            return lastMoodSubmission.receipt
        }
        savingMood = true
        defer { savingMood = false }
        var day = today ?? JournalDayValue(day: Date())
        let now = Date()
        // Reasons live on the mood block's text column, namespaced (no schema change).
        let block = JournalBlockValue(dayID: day.id, kind: .mood, text: JournalMoodReasons.encode(reasons), mood: mood, energy: energy, promptID: feeling?.promptID, createdAt: now, updatedAt: now, ordinal: day.blocks.count)
        day.blocks.append(block)
        day.updatedAt = now
        let previousRepresentative = day.representativeCheckInID
        do {
            let checkIn = MoodEnergyCheckInValue(mood: mood, energy: energy, createdAt: now, representativeDay: day.day, isRepresentative: true)
            day.representativeCheckInID = checkIn.id
            try await repository.saveJournalMood(checkIn, day: day)
            await refreshAfterWriting(day)
            let receipt = MoodEntry(dayID: day.id, blockID: block.id, checkInID: checkIn.id, previousRepresentativeCheckInID: previousRepresentative)
            lastMoodSubmission = (submissionID, receipt)
            return receipt
        } catch {
            // The picker retains its exact selection and owns the only retry.
            reportProblem(String(localized: "Couldn’t save check-in. Try again."))
            return nil
        }
    }

    /// Undo for a mood check-in: the block goes, the check-in goes, and the
    /// day's representative check-in is what it was before.
    @discardableResult
    func undoMood(_ entry: MoodEntry) async -> Bool {
        let source = today?.id == entry.dayID ? today : allDays.first(where: { $0.id == entry.dayID })
        guard var day = source else { return false }
        day.blocks.removeAll { $0.id == entry.blockID }
        for index in day.blocks.indices { day.blocks[index].ordinal = index }
        day.representativeCheckInID = entry.previousRepresentativeCheckInID
        day.updatedAt = Date()
        guard await save(day) else { return false }
        do {
            try await repository.deleteMoodCheckIn(id: entry.checkInID)
        } catch {
            reportProblem(String(localized: "Couldn’t fully remove the check-in."))
        }
        return true
    }

    func updateAudioTranscription(relativePath: String, text: String?) async {
        guard var day = allDays.first(where: { day in
            day.media.contains(where: { $0.kind == .audio && $0.relativePath == relativePath })
        }), let mediaID = day.media.first(where: { $0.relativePath == relativePath })?.id,
        let blockIndex = day.blocks.firstIndex(where: { $0.kind == .audio && $0.mediaID == mediaID }) else {
            errorMessage = String(localized: "Couldn’t find the recording. Nothing was removed.")
            return
        }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        day.blocks[blockIndex].text = trimmed.isEmpty ? nil : trimmed
        day.blocks[blockIndex].updatedAt = Date()
        day.updatedAt = Date()
        await save(day)
    }

    func updatePhoto(dayID: UUID, mediaID: UUID, payload: Data) async {
        guard var day = allDays.first(where: { $0.id == dayID }),
              let mediaIndex = day.media.firstIndex(where: { $0.id == mediaID && $0.kind == .photo }) else {
            errorMessage = String(localized: "Couldn’t find the photo. Nothing changed.")
            return
        }
        day.media[mediaIndex].payload = payload
        day.updatedAt = Date()
        await save(day)
    }

    func moveBlock(dayID: UUID, blockID: UUID, offset: Int) async {
        guard offset != 0,
              var day = allDays.first(where: { $0.id == dayID }),
              let source = day.blocks.firstIndex(where: { $0.id == blockID }) else { return }
        let destination = min(max(0, source + offset), day.blocks.count - 1)
        guard destination != source else { return }
        let block = day.blocks.remove(at: source)
        day.blocks.insert(block, at: destination)
        for index in day.blocks.indices { day.blocks[index].ordinal = index }
        day.updatedAt = Date()
        await save(day)
    }

    /// Saved words can be corrected. The store could only append, move, and
    /// delete, so fixing a typo meant deleting the entry and retyping it.
    /// Empty text is refused rather than saved: removing words is "Delete".
    @discardableResult
    func updateBlockText(dayID: UUID, blockID: UUID, text: String) async -> Bool {
        guard var day = allDays.first(where: { $0.id == dayID }),
              let index = day.blocks.firstIndex(where: { $0.id == blockID }) else { return false }
        guard let updated = JournalBlockTextEdit.apply(text, to: day.blocks[index]) else { return false }
        day.blocks[index] = updated
        day.updatedAt = updated.updatedAt
        return await save(day)
    }

    func discardAudio(relativePath: String) async {
        guard var day = allDays.first(where: { day in
            day.media.contains(where: { $0.kind == .audio && $0.relativePath == relativePath })
        }), let mediaID = day.media.first(where: { $0.relativePath == relativePath })?.id else {
            try? JournalAudioFiles.delete(relativePath: relativePath)
            return
        }
        day.media.removeAll(where: { $0.id == mediaID })
        day.blocks.removeAll(where: { $0.mediaID == mediaID })
        for index in day.blocks.indices { day.blocks[index].ordinal = index }
        day.updatedAt = Date()
        if await save(day) {
            try? JournalAudioFiles.delete(relativePath: relativePath)
        }
    }

    /// The day's title lives in the persisted `summary`. Empty clears it.
    func setTitle(_ title: String, for dayValue: JournalDayValue) async -> Bool {
        var day = dayValue
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        day.summary = trimmed.isEmpty ? nil : trimmed
        day.updatedAt = Date()
        return await save(day)
    }

    func toggleStar(_ dayValue: JournalDayValue) async {
        var day = dayValue
        day.isStarred.toggle()
        day.updatedAt = Date()
        await save(day)
    }

    /// Per-entry AI participation. Changing it re-saves the day so every
    /// downstream index observes the new state on its next pass.
    func setAIExclusion(_ exclusion: JournalAIExclusion, for dayValue: JournalDayValue) async {
        guard dayValue.aiExclusion != exclusion else { return }
        var day = dayValue
        day.aiExclusion = exclusion
        day.updatedAt = Date()
        await save(day)
    }

    /// Removes the day's record and nothing else. A person's delete goes
    /// through `trashDay`, which keeps the day in Recently deleted first.
    func delete(_ day: JournalDayValue) async -> Bool {
        do {
            try await repository.deleteJournalDay(id: day.id)
        } catch {
            reportProblem(String(localized: "Couldn’t delete this day."))
            return false
        }
        do {
            try await indexingService.remove(dayID: day.id)
        } catch {
            // The day is gone from the journal; `load()` rebuilds the index.
            hasBuiltDerivedIndex = false
        }
        await load()
        return true
    }

    @discardableResult
    func save(_ day: JournalDayValue) async -> Bool {
        do {
            try await repository.saveJournalDay(day)
        } catch {
            reportProblem(String(localized: "Couldn’t save that change.")) { [weak self] in
                await self?.save(day)
            }
            return false
        }
        await refreshAfterWriting(day)
        return true
    }

    func refreshAfterWriting(_ day: JournalDayValue) async {
        do {
            try await indexingService.upsert(day)
        } catch {
            // The words are on disk, so this is a save; `load()` rebuilds the index.
            hasBuiltDerivedIndex = false
        }
        await load()
    }

    private var indexingService: JournalIndexingService {
        JournalIndexingService(
            repository: repository, derivedIndex: derivedIndex, derivedPipeline: derivedPipeline, spotlight: spotlight
        )
    }

    var insights: JournalInsightSnapshot {
        JournalInsightService.makeSnapshot(days: allDays)
    }
}
