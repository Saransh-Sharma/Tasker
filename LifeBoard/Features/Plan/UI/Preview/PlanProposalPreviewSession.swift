import Foundation
import Observation
import SwiftUI

/// Where the previewed proposal stands. Its owner decides; Plan only reads it.
enum PlanProposalPhase: Equatable {
    case review
    case applying
    /// `until` is when its Undo ends.
    case applied(message: String, until: Date?)
    /// Undone, set aside, or gone.
    case closed
}

/// A proposal shown on the day. Plan draws it and hands every action back to
/// whoever made it, so there is one apply, one receipt and one Undo.
@MainActor
@Observable
final class PlanProposalPreviewSession: Identifiable {
    struct Actions {
        let phase: @MainActor () -> PlanProposalPhase
        /// The rows that are checked now.
        let changes: @MainActor () -> [ProposalDayChange]
        let canApply: @MainActor () -> Bool
        /// Why it cannot be applied, or why the last try did not land.
        let note: @MainActor () -> String?
        /// Rows whose task has changed since; `nil` when that could not be read.
        let readStaleIDs: @MainActor () async -> Set<UUID>?
        let apply: @MainActor () -> Void
        /// Runs once Plan has seen the apply land.
        let didApply: @MainActor () -> Void
        let undo: @MainActor () async -> Bool
        let returnToChat: @MainActor (_ staleIDs: Set<UUID>) -> Void
    }

    let id = UUID()
    let notPlaced: [ProposalNotPlaced]
    private let actions: Actions
    private var knownStaleIDs: Set<UUID> = []
    /// What was applied. The checked rows are cleared once it lands.
    private var applied: [ProposalDayChange]?
    private var isChecking = false
    private(set) var isSettled = false

    init(notPlaced: [ProposalNotPlaced], actions: Actions) {
        self.notPlaced = notPlaced
        self.actions = actions
    }

    var phase: PlanProposalPhase { actions.phase() }

    var changes: [ProposalDayChange] {
        phase == .review ? actions.changes() : applied ?? actions.changes()
    }

    var note: String? { actions.note() }
    var canApply: Bool { phase == .review && isChecking == false && actions.canApply() }

    var staleIDs: Set<UUID> {
        phase == .review ? knownStaleIDs.intersection(changes.map(\.id)) : []
    }

    func days(now: Date = Date()) -> [PlanningDay] { ProposalDayPreview.days(for: changes, now: now) }

    func preview(on snapshot: PlanDaySnapshot, tasks: [PlanningTaskSummary], now: Date = Date()) -> ProposalDayPreview {
        var preview = ProposalDayPreview.build(
            changes: changes, notPlaced: notPlaced, day: snapshot.day,
            blocks: snapshot.blocks, tasks: tasks,
            staleIDs: staleIDs, now: now
        )
        if case .applied = phase { preview.isSettling = true }
        return preview
    }

    /// Reads the tasks again, so a change made meanwhile shows.
    func refresh() async {
        guard phase == .review, let stale = await actions.readStaleIDs() else { return }
        knownStaleIDs = stale
    }

    /// Looks once more before it writes: a plan that has just changed turns the
    /// bar to "Plan changed" instead.
    func apply() async {
        guard canApply else { return }
        isChecking = true
        defer { isChecking = false }
        await refresh()
        guard phase == .review, staleIDs.isEmpty else { return }
        applied = changes
        actions.apply()
    }

    func didApply() { actions.didApply() }
    /// The real blocks are on the canvas now.
    func settle() { isSettled = true }
    func undo() async -> Bool { await actions.undo() }

    /// The proposal stays pending. Rows that no longer hold are unchecked there
    /// when the person asked to review them.
    func returnToChat(leavingOutStale: Bool) {
        actions.returnToChat(leavingOutStale ? staleIDs : [])
    }
}

/// The one proposal on show. Held apart from Plan's store, which any number of
/// Plan screens build for themselves.
@MainActor
@Observable
final class PlanProposalPreviewCenter {
    static let shared = PlanProposalPreviewCenter()

    private(set) var session: PlanProposalPreviewSession?

    func show(_ session: PlanProposalPreviewSession) { self.session = session }

    func close(_ session: PlanProposalPreviewSession) {
        if self.session === session { self.session = nil }
    }
}

private struct PlanProposalPreviewKey: EnvironmentKey {
    static let defaultValue: ProposalDayPreview? = nil
}

extension EnvironmentValues {
    /// The proposal over the day being drawn, for the canvas.
    var planProposalPreview: ProposalDayPreview? {
        get { self[PlanProposalPreviewKey.self] }
        set { self[PlanProposalPreviewKey.self] = newValue }
    }
}
