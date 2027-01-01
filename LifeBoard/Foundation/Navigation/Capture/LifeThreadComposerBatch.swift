import SwiftUI

extension LifeThreadIntentResolution {
    /// A command ("add a note", "plan my day") keeps its meaning whatever lines
    /// follow it. Only a task or a message can be a list of tasks.
    var mayBeSeveralTasks: Bool {
        switch self {
        case .captureDraft(let draft): draft.kind == .task
        case .answer: true
        case .transactionPreview, .navigation, .clarification, .surfaceAction: false
        }
    }
}

extension LifeThreadComposerHost {
    /// The tasks a list in the field will be reviewed as when it is sent.
    var pendingLines: CaptureSplit? {
        guard composer.destination != .journal, composer.draftText != unsplitText,
              let split = CaptureSplitter.split(composer.draftText), split.isByLine else { return nil }
        return split
    }

    @ViewBuilder
    var splitOffer: some View {
        if composer.destination != .journal, composer.state != .working, dictationController.isRecording == false,
           let split = CaptureSplitter.split(composer.draftText) {
            HStack {
                Button {
                    Haptic.pick.play()
                    reviewBatch(split)
                } label: {
                    Label("Split into \(split.texts.count)", systemImage: "list.bullet")
                }
                .buttonStyle(.lifeBoardChip)
                .accessibilityIdentifier("lifeThread.split")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .transition(.opacity)
        }
    }

    func reviewBatch(_ split: CaptureSplit) {
        lifeThreadComposerIsFocused = false
        liveIntentResolveTask?.cancel()
        composer.dismissInterpretation()
        composer.returnToEditing()
        batchReview = CaptureBatchReview(split.texts)
    }

    /// Adds the reviewed tasks and leaves one receipt, whose Undo deletes them
    /// all. False keeps the sheet open with nothing added.
    func addBatch(_ entries: [CaptureBatchEntry]) async -> Bool {
        let root = CompositionRoot.shared
        guard let projects = root.projectRepository, let useCases = root.useCaseCoordinator else { return false }
        let workspace = BehaviorOccurrenceWorkspace.current
        let saver = CaptureBatchSaver(
            projects: projects,
            manageTags: useCases.manageTags,
            createTask: useCases.createTaskDefinition
        )
        // A failed batch is taken back whole, so the sheet’s own message is enough.
        guard let saved = try? await saver.save(entries) else { return false }

        if entries.contains(where: { $0.parsed.wantsReminder == true }) {
            NotificationCenter.default.post(name: .lifeboardReminderSaved, object: nil)
        }
        let (batch, message) = saved
        let preview = TransactionPreview(
            destination: .plan,
            summary: "Add tasks",
            changes: [message],
            origin: .conversation
        )
        // A read error or workspace switch must never enable a broader
        // deletion. Only the checked, exact-ID reversal is registered.
        var receipt: ActionReceipt?
        if let workspace, workspace == BehaviorOccurrenceWorkspace.current,
           !entries.contains(where: { $0.parsed.repeatPattern != nil }),
           await CaptureBatchUndo.remember(batch, message: message) {
            await lifeBoardMutationCoordinator.prepare(MutationCommand(
                preview: preview,
                apply: { message },
                undo: { try await CaptureBatchUndo.undo(batch.id) }
            ))
            receipt = try? await lifeBoardMutationCoordinator.apply(previewID: preview.id)
        }
        // The tasks exist; if only the receipt failed, it still says so.
        lifeBoardActionReceipt = receipt ?? ActionReceipt(transactionID: preview.id, message: message, canUndo: false)
        CaptureReceiptText.announce(lifeBoardActionReceipt)
        composer.dismissDraft()
        Haptic.commit.play()
        return true
    }
}
