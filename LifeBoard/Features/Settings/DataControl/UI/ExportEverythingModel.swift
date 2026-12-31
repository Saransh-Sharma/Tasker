import Foundation
import Observation

/// One export at a time: the choices, the progress and the file until the
/// share sheet closes.
@MainActor
@Observable
final class ExportEverythingModel {
    enum Phase: Equatable {
        case idle
        case running(Double)
        case failed
        case done(String)
    }

    private(set) var phase: Phase = .idle
    /// Set while the share sheet is open.
    var archive: ExportArchive?
    /// Off every time the sheet opens.
    var includesSensitiveNames = false

    let journal: JournalPrivacyController
    @ObservationIgnored private let archiver: ExportArchiver?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var shared: ExportArchive?

    init(archiver: ExportArchiver?, journal: JournalPrivacyController) {
        self.archiver = archiver
        self.journal = journal
    }

    var isJournalUnlocked: Bool { journal.state == .unlocked }

    var redactsJournal: Bool { journal.policy.excludesSensitiveEntriesFromExport }

    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    func unlockJournal() async { await journal.authenticateIfNeeded() }

    func start() {
        guard isRunning == false else { return }
        guard let archiver else {
            phase = .failed
            return
        }
        phase = .running(0)
        let options = ExportOptions(includesJournal: isJournalUnlocked, includesSensitiveNames: includesSensitiveNames,
                                    redactsJournal: redactsJournal)
        task = Task { [weak self] in
            do {
                let finished = try await archiver.export(options) { [weak self] progress in
                    guard let self, self.isRunning else { return }
                    self.phase = .running(progress)
                }
                guard let self, Task.isCancelled == false else {
                    archiver.discard(finished)
                    return
                }
                if options.includesJournal && (!self.isJournalUnlocked || (!options.redactsJournal && self.redactsJournal)) {
                    archiver.discard(finished)
                    self.phase = .idle
                    return
                }
                self.phase = .idle
                self.shared = finished
                self.archive = finished
            } catch {
                guard Task.isCancelled == false else { return }
                self?.phase = .failed
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        phase = .idle
    }

    /// The share sheet's own answer. Closing it without choosing is not an
    /// export.
    func shareFinished(completed: Bool) {
        if completed, let shared {
            phase = .done(DataControlCopy.exported(leftOutJournal: shared.leftOutJournal))
        }
        archive = nil
    }

    /// However the share sheet went away, the file goes with it.
    func shareClosed() {
        guard let shared else { return }
        archiver?.discard(shared)
        self.shared = nil
    }

    func dismissReceipt() { phase = .idle }

    func close() {
        cancel()
        archiver?.discardAll()
    }
}
