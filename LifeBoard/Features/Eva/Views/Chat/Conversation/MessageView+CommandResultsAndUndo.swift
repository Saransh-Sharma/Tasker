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

    func finishEvaApply(
        message: String,
        appliedCount: Int? = nil,
        appliedRunID: UUID? = nil,
        payloadRunID: UUID? = nil,
        note: String? = nil
    ) {
        Task { @MainActor in
            isApplyingEvaProposal = false
            // The card's own receipt says it when the apply landed; the note
            // names the rows that were left out.
            evaApplyMessage = appliedRunID == nil ? message : note
            if appliedRunID == nil { Haptic.fail.play() }
            if let appliedRunID {
                let undoExpiresAt = Date().addingTimeInterval(30 * 60)
                appliedEvaCardCount = appliedCount
                // The apply has landed by the time this runs, so the commit
                // haptic belongs here. Applying Eva's changes was silent while
                // far smaller actions in the app buzzed.
                Haptic.commit.play()
                appliedEvaRunIDs.insert(appliedRunID)
                if let payloadRunID {
                    appliedEvaRunIDByPayloadRunID[payloadRunID] = appliedRunID
                    appliedEvaUndoExpiresAtByPayloadRunID[payloadRunID] = undoExpiresAt
                }
                selectedEvaCardIDs.removeAll()
                // The receipt names the change where the person will look
                // next, above the composer; the card keeps its own Undo for
                // the thirty-minute window.
                EvaChatReceiptCenter.shared.show(.init(
                    message: message,
                    detail: String(localized: "until \(undoExpiresAt.formatted(date: .omitted, time: .shortened))"),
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
                        undoneEvaRunIDs.insert(payloadRunID)
                        persistProposal { $0.status = .undone }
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
        selectedEvaCardIDs = EvaProposalSelection.suggested(in: proposal.cards)
        evaApplyMessage = nil
    }

    func summaryText(_ summary: String) -> String {
        summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(localized: "Today’s plan")
            : summary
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
