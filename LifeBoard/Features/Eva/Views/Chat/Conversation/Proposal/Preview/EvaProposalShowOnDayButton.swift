import SwiftUI

/// "Show on day": the same proposal, drawn on Plan. Offered only when a checked
/// row says when.
struct EvaProposalShowOnDayButton: View {
    let changes: [ProposalDayChange]
    let show: @MainActor (PlanningDay, EvaProposalDayNavigation) -> Void
    @Environment(\.evaProposalDayNavigation) private var navigation

    var body: some View {
        if let navigation, let day = ProposalDayPreview.openingDay(for: changes, now: Date()) {
            Button("Show on day", systemImage: "calendar") {
                Haptic.pick.play()
                show(day, navigation)
            }
            .buttonStyle(.lifeBoardChip)
            .accessibilityHint("Opens Plan")
            .accessibilityIdentifier("eva.proposal.show_on_day")
        }
    }
}

extension MessageView {
    func proposalShowOnDay(payload: AssistantCardPayload, proposal: EvaProposalReviewPayload) -> some View {
        EvaProposalShowOnDayButton(
            changes: EvaProposalDayChanges.changes(
                in: proposal.cards, selected: selectedEvaCardIDs, overrides: evaCardOverrides
            )
        ) { day, navigation in
            showProposal(payload: payload, proposal: proposal, on: day, navigation: navigation)
        }
        .disabled(isApplyingEvaProposal)
    }

    /// Brings back what was checked, edited or applied on this card when the
    /// sheet it was in has been closed and opened again.
    func adoptProposalDaySession() {
        let messageID = renderModel.id
        guard let kept = EvaProposalDayReturn.shared.session(for: messageID, replacing: cardSessions) else { return }
        cardSessions[messageID] = kept
    }

    private func showProposal(
        payload: AssistantCardPayload,
        proposal: EvaProposalReviewPayload,
        on day: PlanningDay,
        navigation: EvaProposalDayNavigation
    ) {
        guard payload.runID != nil else { return }
        editingEvaCardID = nil
        evaApplyMessage = nil
        EvaProposalDayReturn.shared.keep(cardSessions, messageID: renderModel.id)
        let goBack = navigation.open(day)
        PlanProposalPreviewCenter.shared.show(PlanProposalPreviewSession(
            notPlaced: EvaProposalDayChanges.notPlaced(in: proposal.cards),
            actions: proposalDayActions(payload: payload, proposal: proposal, goBack: goBack)
        ))
    }

    /// Every action is the card's own, so the day and the chat share one apply,
    /// one receipt and one Undo.
    private func proposalDayActions(
        payload: AssistantCardPayload,
        proposal: EvaProposalReviewPayload,
        goBack: @escaping @MainActor (UUID?) -> Void
    ) -> PlanProposalPreviewSession.Actions {
        let sessions = cardSessions
        let messageID = renderModel.id
        let receipt = EvaProposalDayReceipt()
        return PlanProposalPreviewSession.Actions(
            phase: { Self.dayPhase(payload: payload, proposal: proposal, session: sessions[messageID]) },
            changes: {
                EvaProposalDayChanges.changes(
                    in: proposal.cards,
                    selected: sessions[messageID].selectedEvaCardIDs,
                    overrides: sessions[messageID].evaCardOverrides
                )
            },
            canApply: {
                let selected = proposal.cards.filter { sessions[messageID].selectedEvaCardIDs.contains($0.id) }
                return selected.isEmpty == false && EvaProposalSelection.limitFact(for: selected) == nil
            },
            note: {
                let session = sessions[messageID]
                guard session.isApplyingEvaProposal == false else { return nil }
                let selected = proposal.cards.filter { session.selectedEvaCardIDs.contains($0.id) }
                return EvaProposalSelection.limitFact(for: selected) ?? session.evaApplyMessage
            },
            readStaleIDs: { await EvaProposalStaleness.staleIDs(in: EvaProposalSelection.rows(in: proposal.cards)) },
            apply: { applyEvaProposal(payload: payload, proposal: proposal) },
            didApply: { receipt.id = EvaChatReceiptCenter.shared.current?.id },
            undo: { await undoFromDay(payload: payload, receipt: receipt) },
            returnToChat: { staleIDs in
                leaveOut(staleIDs, of: proposal, in: sessions)
                EvaChatScrollTarget.shared.messageID = messageID
                goBack(UUID(uuidString: payload.threadID))
            }
        )
    }

    private static func dayPhase(
        payload: AssistantCardPayload,
        proposal: EvaProposalReviewPayload,
        session: EvaProposalCardSession
    ) -> PlanProposalPhase {
        switch EvaProposalPhase.resolve(payload: payload, session: session) {
        case .review:
            return session.isApplyingEvaProposal ? .applying : .review
        case .applied:
            let count = session.appliedEvaCardCount ?? proposal.appliedCardIDs.count
            return .applied(
                message: EvaProposalSelection.receipt(count),
                until: payload.runID.flatMap { session.appliedEvaUndoExpiresAtByPayloadRunID[$0] }
            )
        case .dismissed, .undone:
            return .closed
        }
    }

    /// Takes the chat's own receipt with it, so Undo is never offered twice.
    private func undoFromDay(payload: AssistantCardPayload, receipt: EvaProposalDayReceipt) async -> Bool {
        let center = EvaChatReceiptCenter.shared
        if let id = receipt.id, center.current?.id == id { return await center.undo() }
        guard let runID = payload.runID, let appliedRunID = cardSession.appliedEvaRunIDByPayloadRunID[runID] else {
            return false
        }
        return await withCheckedContinuation { continuation in
            undoEvaRun(appliedRunID, payloadRunID: runID) { continuation.resume(returning: $0) }
        }
    }

    /// Apply leaves these rows out by itself. Naming and unchecking them first
    /// shows what it will do.
    private func leaveOut(_ staleIDs: Set<UUID>, of proposal: EvaProposalReviewPayload, in sessions: EvaProposalCardSessions) {
        guard staleIDs.isEmpty == false else { return }
        let skipped = proposal.cards.filter { staleIDs.contains($0.id) }
        sessions[renderModel.id].selectedEvaCardIDs.subtract(staleIDs)
        sessions[renderModel.id].evaApplyMessage = EvaProposalStaleness.note(skipping: skipped)
    }
}

/// The chat receipt that belongs to an apply made on the day.
@MainActor
private final class EvaProposalDayReceipt {
    var id: UUID?
}
