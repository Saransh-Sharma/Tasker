//
//  ConversationView.swift
//

import MarkdownUI
import SwiftUI

extension MessageView {
    func undoAssistantRun(_ runID: UUID, payload: AssistantCardPayload) {
        if payload.captureReferences.isEmpty == false, let lane = EvaCaptureLaneFactory.lane {
            isUndoingEvaRun = true
            evaApplyMessage = String(localized: "Undoing…")
            Task {
                do {
                    _ = try await lane.undo(runID: runID)
                    await MainActor.run {
                        isUndoingEvaRun = false
                        evaApplyMessage = String(localized: "Undone")
                    }
                } catch {
                    await MainActor.run {
                        isUndoingEvaRun = false
                        evaApplyMessage = error.localizedDescription
                    }
                }
            }
            return
        }
        undoEvaRun(runID, payloadRunID: payload.runID)
    }

    func recordEvaAppliedRunHistory(
        runID: UUID,
        payload: AssistantCardPayload,
        proposal: EvaProposalReviewPayload,
        selectedCards: [EvaProposalCard]
    ) {
        guard V2FeatureFlags.evaAppliedRunHistory else { return }
        let appliedAt = Date()
        let entry = EvaAppliedRunHistoryEntry(
            runID: runID,
            threadID: payload.threadID,
            prompt: proposal.prompt,
            summary: summaryText(proposal.summary),
            appliedCards: selectedCards,
            discardedCardCount: max(0, proposal.cards.count - selectedCards.count),
            contextReceipt: proposal.contextReceipt,
            appliedAt: appliedAt,
            undoExpiresAt: appliedAt.addingTimeInterval(30 * 60),
            status: AssistantCardStatus.applied.rawValue,
            undoStatus: AssistantCardStatus.undoAvailable.rawValue
        )
        EvaAppliedRunHistoryStore.shared.record(entry)
    }

    /// "Not now" on the whole review: remembered as a dismissed run, so the
    /// applied-changes history can show what was set aside as well as what
    /// was done. Never counted as a failure.
    func recordEvaDismissedRunHistory(runID: UUID, payload: AssistantCardPayload, proposal: EvaProposalReviewPayload) {
        guard V2FeatureFlags.evaAppliedRunHistory else { return }
        let now = Date()
        EvaAppliedRunHistoryStore.shared.record(EvaAppliedRunHistoryEntry(
            runID: runID,
            threadID: payload.threadID,
            prompt: proposal.prompt,
            summary: summaryText(proposal.summary),
            appliedCards: [],
            discardedCardCount: proposal.cards.count,
            contextReceipt: proposal.contextReceipt,
            appliedAt: now,
            undoExpiresAt: now,
            status: "dismissed",
            undoStatus: "unavailable"
        ))
    }

    func finishEvaApply(message: String, appliedRunID: UUID? = nil, payloadRunID: UUID? = nil) {
        Task { @MainActor in
            isApplyingEvaProposal = false
            evaApplyMessage = message
            pendingEvaApplyConfirmationIDs = nil
            if let appliedRunID {
                // The apply has landed by the time this runs, so the commit
                // haptic belongs here. Applying Eva's changes was silent while
                // far smaller actions in the app buzzed.
                Haptic.commit.play()
                appliedEvaRunIDs.insert(appliedRunID)
                if let payloadRunID {
                    appliedEvaRunIDByPayloadRunID[payloadRunID] = appliedRunID
                    appliedEvaUndoExpiresAtByPayloadRunID[payloadRunID] = Date().addingTimeInterval(30 * 60)
                }
                selectedEvaCardIDs.removeAll()
                // The receipt names the change where the person will look
                // next, above the composer; the card keeps its own Undo for
                // the thirty-minute window.
                EvaChatReceiptCenter.shared.show(.init(
                    message: message,
                    undo: {
                        await withCheckedContinuation { continuation in
                            undoEvaRun(appliedRunID, payloadRunID: payloadRunID) { succeeded in
                                continuation.resume(returning: succeeded)
                            }
                        }
                    }
                ))
            }
        }
    }

    func undoEvaRun(_ runID: UUID, payloadRunID: UUID?, completion: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        guard let pipeline = LLMAssistantPipelineFactory.pipeline else {
            evaApplyMessage = String(localized: "Couldn’t undo changes.")
            completion?(false)
            return
        }
        isUndoingEvaRun = true
        evaApplyMessage = String(localized: "Undoing…")
        pipeline.undoAppliedRun(id: runID) { result in
            Task { @MainActor in
                isUndoingEvaRun = false
                switch result {
                case .success:
                    EvaAppliedRunHistoryStore.shared.markUndone(runID: runID)
                    Haptic.decline.play()
                    appliedEvaRunIDs.remove(runID)
                    if let payloadRunID {
                        appliedEvaRunIDByPayloadRunID[payloadRunID] = nil
                        appliedEvaUndoExpiresAtByPayloadRunID[payloadRunID] = nil
                    }
                    evaApplyMessage = String(localized: "Changes undone")
                    completion?(true)
                case .failure(let error):
                    evaApplyMessage = error.localizedDescription
                    completion?(false)
                }
            }
        }
    }

    /// Undo for "Not now": the review returns with its suggested selection.
    func bringBackEvaProposal(runID: UUID, proposal: EvaProposalReviewPayload) {
        dismissedEvaRunIDs.remove(runID)
        selectedEvaCardIDs = Set(proposal.cards.filter(\.isSelectedByDefault).map(\.id))
        evaApplyMessage = nil
    }

    func applyButtonTitle(cards: [EvaProposalCard]) -> String {
        EvaProposalApplyButtonTitleResolver.title(cards: cards, selectedCardIDs: selectedEvaCardIDs)
    }

    func summaryText(_ summary: String) -> String {
        summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(localized: "Today’s plan")
            : summary
    }

    func toneColor(_ tone: EvaProposalTone) -> Color {
        switch tone {
        case .create:
            return Color.lifeboard(.accentPrimary)
        case .edit:
            return Color.lifeboard(.statusWarning)
        case .neutral:
            return Color.lifeboard(.textTertiary)
        case .warning:
            return Color.lifeboard(.statusWarning)
        case .destructive:
            return Color.lifeboard(.statusDanger)
        }
    }

    func iconName(for card: EvaProposalCard) -> String {
        if let icon = card.after?.iconSymbolName ?? card.before?.iconSymbolName {
            return icon
        }
        switch card.kind {
        case .create:
            return "sparkles"
        case .move:
            return "arrow.right"
        case .shorten:
            return "timer"
        case .deferred:
            return "arrow.uturn.forward"
        case .drop, .delete:
            return "trash"
        case .unchanged:
            return "checkmark.seal"
        case .noOp:
            return "info.circle"
        case .needsReview:
            return "exclamationmark.triangle"
        case .edit:
            return "pencil"
        }
    }

    func actionIcon(_ action: EvaProposalAction) -> String {
        switch action {
        case .add:
            return "plus"
        case .save:
            return "checkmark"
        case .edit:
            return "pencil"
        case .discard:
            return "xmark"
        case .show:
            return "eye"
        case .notNow:
            return "moon.zzz"
        }
    }

    @ViewBuilder
    func commandResultCardView(_ result: SlashCommandExecutionResult) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Label(result.commandLabel, systemImage: result.commandID.icon)
                    .font(.lifeboard(.headline))
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                Spacer()
                Text("\(result.totalTaskCount)")
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard(.textTertiary))
            }

            Text(result.summary)
                .font(.lifeboard(.caption1))
                .foregroundStyle(Color.lifeboard(.textSecondary))

            if result.sections.isEmpty {
                Text("No tasks")
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard(.textTertiary))
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    ForEach(Array(result.sections.enumerated()), id: \.offset) { _, section in
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text("\(section.title) (\(section.totalCount))")
                                .font(.lifeboard(.caption1))
                                .foregroundStyle(Color.lifeboard(.textTertiary))

                            ForEach(Array(section.tasks.enumerated()), id: \.element.taskID) { _, item in
                                Button {
                                    logWarning(
                                        event: "chat_slash_card_task_opened",
                                        message: "Opened task detail from slash command card",
                                        fields: [
                                            "command_id": result.commandID.rawValue,
                                            "task_id": item.taskID.uuidString
                                        ]
                                    )
                                    onOpenTaskFromCard?(item.taskSnapshot)
                                } label: {
                                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                        Text(item.title)
                                            .font(.lifeboard(.callout))
                                            .foregroundStyle(Color.lifeboard(.textPrimary))
                                            .multilineTextAlignment(.leading)
                                        HStack(spacing: Theme.Spacing.xs) {
                                            if let dueLabel = item.dueLabel, !dueLabel.isEmpty {
                                                Text(dueLabel)
                                                    .font(.lifeboard(.caption1))
                                                    .foregroundStyle(dueLabelColor(dueLabel))
                                            }
                                            Text(item.projectName)
                                                .font(.lifeboard(.caption1))
                                                .foregroundStyle(Color.lifeboard(.textTertiary))
                                        }
                                    }
                                    .padding(.horizontal, Theme.Spacing.sm)
                                    .padding(.vertical, Theme.Spacing.sm)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.lifeboard(.surfaceSecondary))
                                    .clipShape(
                                        RoundedRectangle(
                                            cornerRadius: Theme.CornerRadius.md,
                                            style: .continuous
                                        )
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Open task \(item.title)")
                                .accessibilityIdentifier("chat.command_card.task_row.\(item.taskID.uuidString)")
                            }
                        }
                    }
                }
            }
        }
    }

    func dueLabelColor(_ dueLabel: String) -> Color {
        // `OverdueAgeFormatter.lateLabel` words an earlier day's task as "3 days old".
        dueLabel.localizedCaseInsensitiveContains(String(localized: "old"))
            ? Color.lifeboard(.statusDanger)
            : Color.lifeboard(.textTertiary)
    }

    func proposalStatusText(_ status: AssistantCardStatus) -> String {
        switch status {
        case .applied:
            return String(localized: "Applied")
        case .rejected:
            return String(localized: "Dismissed")
        case .failed:
            return String(localized: "Couldn’t apply changes. Nothing changed.")
        case .rollbackComplete:
            return String(localized: "Couldn’t apply changes. Nothing changed.")
        case .rollbackFailed:
            return String(localized: "Couldn’t apply all changes. Check your plan.")
        case .undone:
            return String(localized: "Undone")
        case .pending, .confirmed:
            return String(localized: "Not applied yet")
        default:
            return String(localized: "Updated")
        }
    }

    func isUndoExpired(payload: AssistantCardPayload) -> Bool {
        guard let expiresAt = payload.expiresAt else { return true }
        return now >= expiresAt
    }

    func isProposalUndoExpired(payloadRunID: UUID) -> Bool {
        guard let expiresAt = appliedEvaUndoExpiresAtByPayloadRunID[payloadRunID] else { return true }
        return now >= expiresAt
    }

    func undoLabel(payload: AssistantCardPayload) -> String {
        guard let expiresAt = payload.expiresAt else {
            return String(localized: "Undo unavailable")
        }
        let remaining = Int(expiresAt.timeIntervalSince(now) / 60)
        if remaining <= 0 {
            return String(localized: "Undo expired")
        }
        return String(localized: "Undo for \(remaining) min")
    }
}
