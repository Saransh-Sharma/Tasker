import SwiftUI
import SwiftData
import UIKit
import VisionKit

/// The universal capture composer that sits above the dock on every root.
///
/// Lifted out of `FoundationShell` as a whole surface rather than as a set
/// of helpers: it owns a coordinator, a dictation controller, live intent
/// resolution, document scanning, and the receipt/undo path, and splitting those
/// apart would have spread one interaction across several types.
///
/// The shell keeps ownership of every piece of `@State` this reads. The composer
/// is rebuilt whenever the destination changes, so state held here would drop a
/// half-typed draft on every root switch.
struct LifeThreadComposerHost: View {
    let router: AppRouter
    let composer: LifeThreadComposerCoordinator
    let dictationController: UniversalDictationController
    let homeViewModel: HomeViewModel
    let runtime: FoundationCoordinator
    let lifeBoardMutationCoordinator: MutationCoordinator
    let universalInputCoordinator: UniversalInputCoordinator
    let phaseIIRepository: any PhaseIIRepository
    let presentPlanOverdueRescue: (OverdueRescueLaunchContext) -> Void
    @Binding var liveIntentResolveTask: Task<Void, Never>?
    @Binding var composerAudioStore: JournalStore?
    @Binding var showsComposerAudioCapture: Bool
    @Binding var showsDocumentScanner: Bool
    @Binding var lifeBoardActionReceipt: ActionReceipt?
    @FocusState.Binding var lifeThreadComposerIsFocused: Bool
    /// Without a reporting scroll view, keep the full composer visible.
    var scrollObserver: ComposerScrollObserver? = nil
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Namespace private var composerMorph
    @State private var presentation: ComposerPresentation = .capsule
    /// Set when the microphone or speech permission is off: the alert offers
    /// Settings, where it can be turned back on, instead of a dead-end OK.
    @State private var dictationDeniedMessage: String?
    @State var valuePicker = ComposerPickerFocus()
    @State var factSelection: TextSelection?
    @State var batchReview: CaptureBatchReview?
    /// A list the person chose not to split. Sending it again sends it whole.
    @State var unsplitText: String?

    /// The field goes quiet while a submit is working or dictation owns the text.
    private var composerFieldIsEnabled: Bool {
        composer.state != .working
            && dictationController.phase != .preparing
            && dictationController.phase != .recording
    }

    var body: some View {
        host(router: router)
    }



    /// One ordered capture tray. Kinds with a working capture host each get a
    /// visible control — `habit`, `trackerEntry` and `timeBlock` previously had
    /// hosts wired with no way to reach them.
}

/// The compression decision, in its own extension.
///
/// Separated from the struct above for the file-size gate's `largest` metric —
/// the `-Onone` stack predictor. `LifeThreadComposerHost` assembles nine
/// conditional sections in one body and was already the largest declaration in
/// the file; the orb branch pushed it past the ceiling.
extension LifeThreadComposerHost {
    /// Recomputed from observable state rather than stored. Storing it would let
    /// the never-collapse rules go stale in the window between a scroll event
    /// and a composer state change — which is precisely when a draft would be
    /// lost.
    var resolvedPresentation: ComposerPresentation {
        guard let scrollObserver else { return .capsule }
        return ComposerCompressionPolicy.presentation(
            ComposerCompressionInput(
                contentOffset: scrollObserver.contentOffset,
                isTrackingDownward: scrollObserver.isTrackingDownward,
                composerState: composer.state,
                hasDraft: composer.hasDraft,
                hasPreview: composer.preview != nil,
                hasReceipt: lifeBoardActionReceipt != nil,
                // A pending focus request restores the capsule so its field
                // exists to take the keyboard.
                isKeyboardFocused: lifeThreadComposerIsFocused || composer.hasPendingFocusRequest,
                voiceOverEnabled: voiceOverEnabled
            ),
            current: presentation
        )
    }
}

extension LifeThreadComposerHost {
    /// The composer's whole surface. It lives in the extension rather than
    /// the struct for the same reason `resolvedPresentation` does: this one
    /// function is ~380 lines of conditional sections, and the file-size gate's
    /// `largest` metric is the `-Onone` stack-overflow predictor.
    @ViewBuilder
    private func host(router: AppRouter) -> some View {
        @Bindable var composer = composer
        VStack(spacing: 8) {
            if let preview = composer.preview {
                ComposerPreviewCard(
                    preview: preview,
                    onApply: { applyLifeThreadPreview(preview, router: router) },
                    onEdit: {
                        composer.draftText = preview.summary
                        composer.focus()
                        lifeThreadComposerIsFocused = true
                        Task { await lifeBoardMutationCoordinator.discard(previewID: preview.id) }
                    },
                    onNotNow: {
                        composer.settle()
                        Task {
                            await lifeBoardMutationCoordinator.discard(previewID: preview.id)
                            try? await Task.sleep(for: .milliseconds(180))
                            await MainActor.run { composer.finishSettling() }
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let receipt = router.shellReceipt {
                ReceiptBar(
                    ActionReceiptPresentation(id: receipt.id, message: receipt.message, detail: receipt.detail),
                    undo: receipt.undo.map { undo in
                        {
                            Task { @MainActor in
                                if await undo() {
                                    router.shellReceipt = nil
                                } else {
                                    Haptic.fail.play()
                                    router.shellReceipt = ShellReceipt(
                                        message: String(localized: "Couldn\u{2019}t undo that. Try again."),
                                        destination: receipt.destination,
                                        undo: receipt.undo
                                    )
                                }
                            }
                        }
                    },
                    destination: receipt.destination,
                    onDismiss: { router.shellReceipt = nil }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityIdentifier("shell.receipt")
            }

            if let receipt = lifeBoardActionReceipt {
                CaptureReceiptBar(
                    receipt: receipt,
                    onUndo: { undoLifeThreadReceipt(receipt, router: router) },
                    onDismiss: { lifeBoardActionReceipt = nil },
                    onOpen: {
                        if let id = receipt.taskID { router.navigate(.taskDetail(id), in: .plan) }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let clarification = composer.clarification {
                ComposerClarificationRow(
                    clarification: clarification,
                    onDismiss: { composer.dismissClarification() },
                    onChoose: { option in
                        lifeThreadComposerIsFocused = false
                        composer.dismissClarification()
                        ComposerPlainPhraseChoice.didChoose(option)
                        handleLifeThreadResolution(option.resolution, router: router)
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if dictationController.isRecording == false, composer.state != .working {
                ComposerTokenSuggestionRow(
                    draftText: composer.draftText,
                    catalog: CaptureSuggestionCatalog.shared
                ) { completed in
                    composer.draftText = completed
                }
            }

            splitOffer

            if let interpretation = composer.interpretation, showsInterpretationRow, pendingLines == nil {
                ComposerFittingScroll {
                    ComposerInterpretationRow(
                        interpretation: interpretation,
                        onAccept: {
                            // Accepting the row is a send, and sending ends editing.
                            lifeThreadComposerIsFocused = false
                            let resolution = interpretation.resolution
                            composer.dismissInterpretation()
                            handleLifeThreadResolution(resolution, router: router)
                        },
                        edits: composer.captureEdits,
                        picker: $valuePicker,
                        onClear: { composer.clear($0) },
                        onDismiss: { composer.dismissInterpretation() }
                    )
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if dictationController.isRecording || dictationController.phase == .preparing || dictationController.phase == .finalizing {
                HStack(spacing: 8) {
                    let phaseLabel: String = {
                        switch dictationController.phase {
                        case .preparing: return String(localized: "Starting…")
                        case .finalizing: return String(localized: "Finishing…")
                        default: return String(localized: "Listening")
                        }
                    }()
                    // The one ambient loop here, and it stops under Reduce
                    // Motion, Calm, and Low Power (`breathingPulse`).
                    Circle()
                        .fill(dictationController.phase == .preparing || dictationController.phase == .finalizing
                              ? Color(SemanticColorTokens.inkSecondary)
                              : Color.lifeboard(.statusDanger))
                        .frame(width: 8, height: 8)
                        .breathingPulse(min: dictationController.phase == .recording ? 0.55 : 1, max: 1, duration: 0.8)
                        // The pulse starts on appear; a new identity when
                        // recording begins lets it start then.
                        .id(dictationController.phase == .recording)
                    Text("\(phaseLabel) \(formatElapsedSeconds(dictationController.elapsedSeconds))")
                        .font(.caption.weight(.medium))
                        .nightSkyAwareForeground(Color(SemanticColorTokens.inkSecondary))
                        .accessibilityLabel("\(phaseLabel) elapsed \(dictationController.elapsedSeconds) seconds")
                        .accessibilityIdentifier("lifeThread.composer.dictation.badge")
                    Spacer()
                }
                .padding(.horizontal, 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if composer.state == .tools {
                let tools = composerTools
                ComposerToolTray(toolIDs: tools.map(\.id), reduceMotion: reduceMotion) { id in
                    if let tool = tools.first(where: { $0.id == id }) { composerToolChip(tool, router: router) }
                }
                .transition(.opacity)
                .accessibilityIdentifier("lifeThread.composer.tools")
            }

            if let workingLabel = composer.workingLabel {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(workingLabel)
                        .font(.caption.weight(.medium))
                        .nightSkyAwareForeground(Color(SemanticColorTokens.inkSecondary))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .accessibilityElement(children: .combine)
            }

            if let recovery = composer.recovery {
                HStack(spacing: 12) {
                    Text(composer.recoveryMessage ?? String(localized: "Your draft is still here."))
                        .font(.caption)
                        .nightSkyAwareForeground(Color(SemanticColorTokens.inkSecondary))
                    Spacer(minLength: 8)
                    Button(recovery == .continue ? "Continue" : "Try again") {
                        submitLifeThreadComposer(router: router)
                    }
                    .buttonStyle(.lifeBoardPrimaryCompact)
                    .controlSize(.small)
                    .accessibilityHint("Keeps your draft")
                }
                .padding(.horizontal, 12)
                .accessibilityIdentifier("lifeThread.composer.recovery")
            }

            if presentation == .orb {
                ComposerCaptureOrb(morphNamespace: composerMorph) {
                    // Tap always restores, whatever the scroll position —
                    // DESIGN.md: "it must restore at the top or on tap."
                    presentation = .capsule
                    composer.requestFocus()
                }
            } else {
            HStack(spacing: 8) {
                Button {
                    withAnimation(MotionProfile.controlMorph.animation(reduceMotion: reduceMotion)) {
                        composer.state == .tools ? composer.closeTools() : composer.showTools()
                    }
                    Haptic.pick.play()
                } label: {
                    // The plus rotates into the close glyph rather than
                    // swapping, so the control reads as one object opening.
                    Image(systemName: "plus")
                        .lifeboardFont(.title2)
                        .rotationEffect(.degrees(composer.state == .tools ? 45 : 0))
                        .frame(width: 44, height: 44)
                        // Without an explicit shape the hit region collapses to
                        // the glyph itself, well under the 44pt minimum.
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(
                    composer.state == .working
                        || dictationController.phase == .preparing
                        || dictationController.phase == .recording
                        || dictationController.phase == .finalizing
                )
                .accessibilityLabel(composer.state == .tools ? "Close tools" : "Open tools")
                .accessibilityIdentifier("lifeThread.composer.toolsToggle")

                TextField(text: Binding(
                    get: { composer.draftText },
                    set: { text in
                        dictationController.acceptManualEdit(text)
                        composer.draftText = text
                    }
                ), selection: $factSelection, axis: .vertical) {
                    Text(visibleComposerHint)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
                    .lineLimit(ComposerFieldLines.range(for: composer.draftText))
                    .focused($lifeThreadComposerIsFocused)
                    // UIKit reads the Return label once on focus.
                    // Keep Send stable as the draft changes.
                    .submitLabel(.send)
                    .onSubmit {
                        if dictationController.phase != .finalizing { submitLifeThreadComposer(router: router) }
                    }
                    .background {
                        if V2FeatureFlags.captureHighlightingV1Enabled {
                            CaptureHighlightTint(
                                text: composer.draftText,
                                highlights: CaptureHighlightMapper.highlights(for: composer.draftText, dismissing: composer.captureDismissals),
                                palette: CaptureHighlightMapper.palette
                            )
                        }
                    }
                    .accessibilityLabel(Text(composerPlaceholder(for: composer.destination)))
                    .disabled(composerFieldIsEnabled == false)
                    .composerKeyboardBar(
                        isFocused: $lifeThreadComposerIsFocused,
                        doneIdentifier: "lifeThread.composer.dismissKeyboard"
                    ) { composerTokenKeys }
                    .onChange(of: composer.hasPendingFocusRequest, initial: true) { _, _ in
                        consumeFocusRequestIfNeeded()
                    }
                    .onChange(of: lifeThreadComposerIsFocused) { _, focused in
                        if focused {
                            composer.focus()
                            CaptureSuggestionCatalog.shared.refresh()
                        } else {
                            composer.blur()
                        }
                    }
                    .onChange(of: composer.draftText) { oldValue, newValue in
                        // A vertical-axis field spends Return on a newline and
                        // never fires `onSubmit`. `ReturnKeyPolicy` tells a
                        // typed Return — anywhere, autocorrected or not — from
                        // a paste, which must never send itself.
                        guard dictationController.phase != .finalizing else { return }
                        guard dictationController.isRecording == false else {
                            return liveResolveComposerIntent(router: router)
                        }
                        switch ReturnKeyPolicy.classify(old: oldValue, new: newValue) {
                        case .returnKey(let text):
                            composer.draftText = text
                            submitLifeThreadComposer(router: router)
                        case .trimmed(let text): composer.draftText = text
                        case .edit: liveResolveComposerIntent(router: router)
                        }
                    }
                    .onChange(of: dictationController.draftText) { _, newValue in
                        // Pull the live transcript back into the composer's
                        // editable text during recording. Don't run intent
                        // resolution from here — it's driven by the
                        // `composer.draftText` change above (and is
                        // suppressed during active recording).
                        guard dictationController.isRecording else { return }
                        if composer.draftText != newValue {
                            composer.draftText = newValue
                        }
                    }
                    .onChange(of: dictationController.recovery) { _, recovery in
                        guard let recovery else { return }
                        switch recovery.phase {
                        case .denied:
                            dictationDeniedMessage = recovery.message
                            composer.cancelDictating(
                                restoringText: dictationController.draftText.isEmpty ? composer.draftText : dictationController.draftText
                            )
                        case .unsupportedLocale, .assetInstallFailed:
                            runtime.router.activeAlert = .init(
                                title: String(localized: "Couldn’t start dictation"),
                                message: recovery.message
                            )
                            composer.cancelDictating(
                                restoringText: dictationController.draftText.isEmpty ? composer.draftText : dictationController.draftText
                            )
                        case .failed:
                            runtime.router.activeAlert = .init(
                                title: "Dictation paused",
                                message: recovery.message
                            )
                            composer.finishDictating(composedText: dictationController.draftText)
                        case .idle, .preparing, .recording, .finalizing:
                            break
                        }
                    }
                    .alert(
                        "Dictation is off",
                        isPresented: Binding(
                            get: { dictationDeniedMessage != nil },
                            set: { if $0 == false { dictationDeniedMessage = nil } }
                        )
                    ) {
                        Button("Open Settings") {
                            dictationDeniedMessage = nil
                            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                            UIApplication.shared.open(url)
                        }
                        Button("Not now", role: .cancel) { dictationDeniedMessage = nil }
                    } message: {
                        Text(dictationDeniedMessage ?? "")
                    }
                    .accessibilityIdentifier("home.lifeThread.composer")

                if dictationController.isRecording || dictationController.phase == .preparing || dictationController.phase == .finalizing {
                    Button {
                        cancelComposerDictation()
                    } label: {
                        Label("Cancel", systemImage: "xmark.circle.fill")
                            .labelStyle(.iconOnly)
                            .lifeboardFont(.headline)
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                            .frame(width: 44, height: 44)
                            .background(Color.lifeboard(.surfaceSecondary), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(composer.state == .working)
                    .accessibilityLabel("Cancel dictation")
                    .accessibilityIdentifier("lifeThread.composer.dictation.cancel")

                    Button {
                        stopComposerDictation()
                    } label: {
                        Label("Done", systemImage: "stop.fill")
                            .labelStyle(.iconOnly)
                            .lifeboardFont(.headline)
                            .foregroundStyle(Color(SemanticColorTokens.foundationSurfaceSolid))
                            .frame(width: 44, height: 44)
                            .background(Color(SemanticColorTokens.inkPrimary), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(composer.state == .working)
                    .disabled(dictationController.phase == .finalizing)
                    .accessibilityLabel("Stop dictation")
                    .accessibilityIdentifier("lifeThread.composer.dictation.done")
                } else {
                    Button {
                        if composer.hasDraft {
                            submitLifeThreadComposer(router: router)
                        } else {
                            beginComposerAudioCapture()
                        }
                    } label: {
                        Image(systemName: composer.hasDraft ? "arrow.up" : "mic")
                            .lifeboardFont(.headline)
                            .foregroundStyle(Color(SemanticColorTokens.foundationSurfaceSolid))
                            .frame(width: 44, height: 44)
                            .background(Color(SemanticColorTokens.inkPrimary), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(composer.state == .working)
                    // "Interpret input" was internal vocabulary read aloud to
                    // the person. `DESIGN.md`: plain language, never internal
                    // terminology.
                    .accessibilityLabel(
                        composer.hasDraft
                            ? "Send"
                            : (V2FeatureFlags.universalInputDictationEnabled ? "Dictate" : "Record a voice note")
                    )
                    .accessibilityIdentifier("lifeThread.composer.send")
                }
            }
            .padding(8)
            // `Radius.dock` (30) is the token for dock and composer clusters;
            // 27 was off the shape vocabulary entirely.
            .lifeBoardGlassSurface(cornerRadius: Radius.dock, interactive: true)
            .overlay { composerBorder }
            .lifeboardElevation(.e3, cornerRadius: Radius.dock, includesBorder: false)
            // Shares its identity with the orb, so the two are one surface
            // changing shape rather than two views crossfading. Both sit inside
            // the shell's single GlassEffectContainer, which is what lets the
            // shrinking capsule genuinely refract into the dock beneath it.
            .matchedGeometryEffect(id: "foundation.composer.capsule", in: composerMorph)
            .lifeBoardGlassIdentity(.capture)
            }

            openValuePicker
        }
        .sheet(item: $batchReview, onDismiss: { unsplitText = composer.draftText }) { review in
            CaptureBatchSheet(review: review) { await addBatch($0) }
        }
        // Dictated words are read like typed ones once they are in the field.
        .onChange(of: composer.state) { previous, next in
            if previous == .dictating, next == .focused { liveResolveComposerIntent(router: router) }
        }
        .animation(MotionProfile.controlMorph.animation(reduceMotion: reduceMotion), value: composer.state)
        .lifeBoardMotion(.controlMorph, value: presentation)
        .onChange(of: resolvedPresentation) { previous, next in
            guard previous != next else { return }
            presentation = next
            // No haptic: scrolling past a threshold is not a commit, a selection
            // or a direct-manipulation settle, and buzzing on every compress and
            // restore made ordinary scrolling feel like a series of decisions.
        }
    }
}
