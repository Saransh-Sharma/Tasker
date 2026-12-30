import Foundation
import Observation

/// Behind the "Delete everything" screen, and the only caller of `DataEraser`.
@MainActor
@Observable
final class DeleteEverythingModel {
    enum Phase: Equatable {
        case loading
        case unavailable
        case ready(DataControlSource.Surroundings)
        case deleting(WipeStepID?)
        case stopped(WipeReport)
        case finished
    }

    private(set) var phase: Phase = .loading
    /// Set when the person could not be recognised.
    private(set) var notice: String?

    @ObservationIgnored private let source: DataControlSource?
    @ObservationIgnored private let isJournalLockOn: @MainActor () -> Bool
    @ObservationIgnored private let authenticator: any JournalLockAuthenticating
    @ObservationIgnored private let clock: @MainActor () -> Date
    /// Returns the app to first run. True means the synced store's file is
    /// still sending deletions and must stay.
    @ObservationIgnored private let restart: @MainActor (Bool) async -> Void

    @ObservationIgnored private var permit: DeletionPermit?
    @ObservationIgnored private var steps: [WipeStep] = []
    @ObservationIgnored private var skipped: Set<WipeStepID> = []
    @ObservationIgnored private var isBusy = false

    init(
        source: DataControlSource?,
        isJournalLockOn: @escaping @MainActor () -> Bool,
        authenticator: any JournalLockAuthenticating,
        clock: @escaping @MainActor () -> Date = { Date() },
        restart: @escaping @MainActor (Bool) async -> Void
    ) {
        self.source = source
        self.isJournalLockOn = isJournalLockOn
        self.authenticator = authenticator
        self.clock = clock
        self.restart = restart
    }

    var surroundings: DataControlSource.Surroundings? {
        if case .ready(let found) = phase { return found }
        return nil
    }

    /// Leaving is safe until the stores are closed.
    var canClose: Bool {
        switch phase {
        case .loading, .unavailable, .ready: true
        case .deleting, .finished: false
        case .stopped(let report): report.removed.contains(.records) == false
        }
    }

    func load() async {
        guard let source else {
            phase = .unavailable
            return
        }
        do {
            phase = .ready(try await source.survey())
        } catch {
            phase = .unavailable
        }
    }

    func openConfirmation() -> DeletionConfirmation {
        notice = nil
        return DeletionConfirmation(openedAt: clock())
    }

    /// True once deleting is allowed. Nothing has gone yet; `run` does that.
    func confirm(_ confirmation: DeletionConfirmation) async -> Bool {
        guard isBusy == false, let source, let found = surroundings else { return false }
        isBusy = true
        defer { isBusy = false }

        // Without a passcode no lock can open, so none can be asked for; the
        // journal treats that device the same way.
        let needsAuthentication = isJournalLockOn() && authenticator.canAuthenticate
        var isAuthenticated = false
        if needsAuthentication, confirmation.secondsLeft(at: clock()) == 0 {
            do {
                try await authenticator.authenticate(reason: String(localized: "Delete everything"))
                isAuthenticated = true
            } catch {
                notice = String(localized: "Couldn’t verify it’s you.")
                return false
            }
        }
        guard let permit = confirmation.permit(
            at: clock(), needsAuthentication: needsAuthentication, isAuthenticated: isAuthenticated
        ) else { return false }

        self.permit = permit
        steps = source.steps(found)
        phase = .deleting(nil)
        return true
    }

    /// Runs what `confirm` allowed, or what is left of it.
    func run() async {
        guard isBusy == false, let permit else { return }
        isBusy = true
        defer { isBusy = false }

        var removed: Set<WipeStepID> = []
        if case .stopped(let report) = phase { removed = Set(report.removed) }
        phase = .deleting(nil)
        let report = await DataEraser.run(
            steps, permit: permit, alreadyRemoved: removed, skipping: skipped,
            onStart: { [weak self] step in self?.phase = .deleting(step) }
        )
        guard Set(report.notRemoved).isSubset(of: skipped) else {
            phase = .stopped(report)
            return
        }
        phase = .finished
        await restart(skipped.contains(.iCloud))
    }

    /// The network step that stopped everything, if one did.
    func skippableStep(in report: WipeReport) -> WipeStepID? {
        report.notRemoved.first { $0.canBeSkipped && skipped.contains($0) == false }
    }

    func deleteTheRest(without step: WipeStepID) async {
        guard isBusy == false else { return }
        skipped.insert(step)
        await run()
    }

    /// The stores are gone but something small is not: begin again anyway.
    func startAgain() async {
        guard isBusy == false else { return }
        phase = .finished
        await restart(skipped.contains(.iCloud))
    }
}
