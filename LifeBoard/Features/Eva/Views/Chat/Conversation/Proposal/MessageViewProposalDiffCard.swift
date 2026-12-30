import LifeBoardUI
import SwiftData
import SwiftUI

/// Where a proposal stands, from this session's record and the saved card.
enum EvaProposalPhase: Equatable {
    case review
    case dismissed
    /// `undoRunID` is nil once the app no longer holds the run's Undo.
    case applied(undoRunID: UUID?)
    case undone

    static func resolve(payload: AssistantCardPayload, session: EvaProposalCardSession) -> EvaProposalPhase {
        guard let runID = payload.runID else { return .review }
        if let appliedRunID = session.appliedEvaRunIDByPayloadRunID[runID] { return .applied(undoRunID: appliedRunID) }
        if session.undoneEvaRunIDs.contains(runID) || payload.status == .undone { return .undone }
        if payload.status == .applied { return .applied(undoRunID: nil) }
        return session.dismissedEvaRunIDs.contains(runID) ? .dismissed : .review
    }
}

/// A proposed change as a diff: a count, one row per change, what did not fit,
/// where it came from, and one tap to apply. Everything the button applies can
/// be undone, so nothing asks twice.
extension MessageView {
    func evaProposalCardView(payload: AssistantCardPayload, proposal: EvaProposalReviewPayload) -> some View {
        let phase = EvaProposalPhase.resolve(payload: payload, session: cardSession)
        let rows = EvaProposalSelection.rows(in: proposal.cards)
        let isEditable = phase == .review && payload.runID != nil && isApplyingEvaProposal == false
        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(EvaProposalSelection.countTitle(rows.count))
                .lifeboardFont(.headline)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("eva.proposal.count")

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                ForEach(rows) { card in
                    proposalRow(card, isEditable: isEditable, showsCheckbox: phase == .review)
                }
            }

            proposalLeftovers(EvaProposalSelection.leftovers(in: proposal.cards))
            proposalSourceLine(proposal)

            if let evaApplyMessage {
                Text(evaApplyMessage)
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }

            proposalFooter(phase, payload: payload, proposal: proposal, hasRows: rows.isEmpty == false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .onAppear {
            adoptProposalDaySession()
            // Once: rows someone unchecked stay unchecked after scrolling away.
            guard hasSeededEvaSelection == false else { return }
            hasSeededEvaSelection = true
            selectedEvaCardIDs = EvaProposalSelection.suggested(in: proposal.cards)
        }
    }

    // MARK: Rows

    private func proposalRow(_ card: EvaProposalCard, isEditable: Bool, showsCheckbox: Bool) -> some View {
        let isSelected = selectedEvaCardIDs.contains(card.id)
        let title = evaCardOverrides[card.id]?.title.flatMap { $0.isEmpty ? nil : $0 } ?? card.title
        let change = EvaProposalDiff.text(for: card, override: evaCardOverrides[card.id])
        return VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                Button {
                    Haptic.pick.play()
                    toggleEvaSelection(card)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                        if showsCheckbox {
                            Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                .lifeboardFont(.title3)
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .foregroundStyle(Color.lifeboard(isSelected ? .accentPrimary : .textTertiary))
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title)
                                .lifeboardFont(.bodyStrong)
                                .foregroundStyle(Color.lifeboard(.textPrimary))
                            Text(change)
                                .lifeboardFont(.caption1)
                                .foregroundStyle(Color.lifeboard(.textSecondary))
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isEditable == false)
                .accessibilityLabel("\(title), \(change)")
                .accessibilityAddTraits(showsCheckbox && isSelected ? [.isSelected] : [])
                .accessibilityIdentifier("eva.proposal.row")

                proposalRowMenu(card, isEditable: isEditable)
            }
            if isEditable, editingEvaCardID == card.id {
                evaCardInlineEditor(card)
            }
        }
    }

    @ViewBuilder
    private func proposalRowMenu(_ card: EvaProposalCard, isEditable: Bool) -> some View {
        let canOpen = evaTaskDefinition(for: card) != nil && onOpenTaskFromCard != nil
        if isEditable || canOpen {
            Menu {
                if isEditable {
                    Button("Edit", systemImage: "pencil") {
                        editingEvaCardID = editingEvaCardID == card.id ? nil : card.id
                        selectedEvaCardIDs.insert(card.id)
                    }
                }
                if canOpen {
                    Button("Open task", systemImage: "arrow.up.forward.app") { openEvaProposalCard(card) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Options for \(card.title)")
            .accessibilityIdentifier("eva.proposal.row.menu")
        }
    }

    /// What Eva left out, each with its reason; then what has to be done by hand.
    @ViewBuilder
    private func proposalLeftovers(_ cards: [EvaProposalCard]) -> some View {
        let unplaced = cards.filter { $0.commandIndexes.isEmpty }
        let byHand = cards.filter { $0.commandIndexes.isEmpty == false }
        if unplaced.isEmpty == false {
            proposalLeftoverGroup(String(localized: "Not placed · \(unplaced.count)"), cards: unplaced)
        }
        if byHand.isEmpty == false {
            proposalLeftoverGroup(String(localized: "Not applied here · \(byHand.count)"), cards: byHand)
        }
    }

    private func proposalLeftoverGroup(_ title: String, cards: [EvaProposalCard]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .lifeboardFont(.caption1)
                .fontWeight(.semibold)
                .foregroundStyle(Color.lifeboard(.textSecondary))
            ForEach(cards) { card in
                Text("\(card.title) · \(card.subtitle)")
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("eva.proposal.leftovers")
    }

    private func proposalSourceLine(_ proposal: EvaProposalReviewPayload) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 4) {
                Text(summaryText(proposal.summary))
                ForEach(proposal.contextReceipt.sources, id: \.self) { Text($0) }
            }
            .lifeboardFont(.caption1)
            .foregroundStyle(Color.lifeboard(.textSecondary))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        } label: {
            AdaptiveStack(spacing: Theme.Spacing.sm) {
                Text(proposal.contextReceipt.compactReviewText)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("Why?")
                    .foregroundStyle(Color.lifeboard(.textPrimary))
            }
            .lifeboardFont(.caption1)
            .frame(minHeight: 44)
        }
        .tint(Color.lifeboard(.textSecondary))
        .accessibilityIdentifier("eva.proposal.source")
    }

    // MARK: Actions

    @ViewBuilder
    private func proposalFooter(
        _ phase: EvaProposalPhase,
        payload: AssistantCardPayload,
        proposal: EvaProposalReviewPayload,
        hasRows: Bool
    ) -> some View {
        switch phase {
        case .review:
            if hasRows, let runID = payload.runID {
                proposalActions(runID: runID, payload: payload, proposal: proposal)
            }
        case .dismissed:
            proposalOutcome(String(localized: "Not applied"), identifier: "eva.proposal.not_now.receipt") {
                Button("Bring back") {
                    guard let runID = payload.runID else { return }
                    Haptic.pick.play()
                    bringBackEvaProposal(runID: runID, proposal: proposal)
                }
                .buttonStyle(.lifeBoardChip)
                .accessibilityIdentifier("eva.proposal.bring_back")
            }
        case .applied(let undoRunID):
            let count = appliedEvaCardCount ?? proposal.appliedCardIDs.count
            proposalOutcome(EvaProposalSelection.receipt(count), identifier: "eva.proposal.receipt") {
                if let undoRunID, let payloadRunID = payload.runID,
                   let until = appliedEvaUndoExpiresAtByPayloadRunID[payloadRunID], until > max(now, Date()) {
                    Button("Undo") { undoEvaRun(undoRunID, payloadRunID: payloadRunID) }
                        .buttonStyle(.lifeBoardChip)
                        .disabled(isUndoingEvaRun)
                        .accessibilityIdentifier("eva.proposal.undo")
                    Text("until \(until.formatted(date: .omitted, time: .shortened))")
                        .lifeboardFont(.caption1)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                }
            }
        case .undone:
            EmptyView()
        }
    }

    private func proposalOutcome(
        _ message: String,
        identifier: String,
        @ViewBuilder actions: () -> some View
    ) -> some View {
        AdaptiveStack(spacing: Theme.Spacing.sm) {
            Text(message)
                .lifeboardFont(.bodyStrong)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .accessibilityIdentifier(identifier)
            actions()
        }
    }

    private func proposalActions(
        runID: UUID,
        payload: AssistantCardPayload,
        proposal: EvaProposalReviewPayload
    ) -> some View {
        let selected = proposal.cards.filter { selectedEvaCardIDs.contains($0.id) }
        let limitFact = EvaProposalSelection.limitFact(for: selected)
        return VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if let limitFact {
                Text(limitFact)
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
            }
            proposalShowOnDay(payload: payload, proposal: proposal)
            AdaptiveStack(spacing: Theme.Spacing.sm) {
                Button("Not now") { setAsideEvaProposal(runID: runID, payload: payload, proposal: proposal) }
                    .buttonStyle(.lifeBoardChip)
                    .disabled(isApplyingEvaProposal)
                    .accessibilityIdentifier("eva.proposal.not_now")
                Spacer(minLength: 0)
                Button(EvaProposalSelection.applyTitle(selected.count)) {
                    applyEvaProposal(payload: payload, proposal: proposal)
                }
                .buttonStyle(.lifeBoardPrimaryCompact)
                .disabled(isApplyingEvaProposal || selected.isEmpty || limitFact != nil)
                .accessibilityIdentifier("eva.proposal.apply_selected")
            }
        }
    }

    private func setAsideEvaProposal(
        runID: UUID,
        payload: AssistantCardPayload,
        proposal: EvaProposalReviewPayload
    ) {
        dismissedEvaRunIDs.insert(runID)
        editingEvaCardID = nil
        recordEvaDismissedRunHistory(runID: runID, payload: payload, proposal: proposal)
        Haptic.pick.play()
        EvaChatReceiptCenter.shared.show(.init(
            message: String(localized: "Not applied"),
            detail: nil,
            undo: {
                bringBackEvaProposal(runID: runID, proposal: proposal)
                return true
            }
        ))
    }

    /// Saves where the proposal stands, so it reads the same after a relaunch.
    @MainActor
    func persistProposal(_ update: (inout AssistantCardPayload) -> Void) {
        let messageID = renderModel.id
        var descriptor = FetchDescriptor<Message>(predicate: #Predicate<Message> { message in
            message.id == messageID
        })
        descriptor.fetchLimit = 1
        guard let message = try? modelContext.fetch(descriptor).first,
              var payload = AssistantCardCodec.decode(from: message.content),
              payload.evaProposal != nil else { return }
        update(&payload)
        message.content = AssistantCardCodec.encode(payload)
        try? modelContext.save()
    }
}
