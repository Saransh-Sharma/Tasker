import SwiftUI
import UIKit

// Journal's two capture surfaces.
//
// Extracted from `LifeBoardTrackAndJournalViews.swift` rather than converted in
// place: that file is pinned by the file-size ratchet and may only shrink, and
// the migration adds a section struct per section. Removing these two takes
// roughly 280 lines and two top-level types off it, which is the direction the
// baseline wants anyway.

// MARK: - Text

struct JournalTextComposer: View {
    let title: String
    let prompt: JournalPrompt
    let initialText: String
    let onDraftChanged: (String, Int?) -> Void
    /// Returns whether the entry reached disk, so the commit control can report
    /// what actually happened instead of assuming.
    let onSave: (String) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var committed = false
    @State private var commitPhase: LifeBoardComposerPhase = .idle

    init(
        title: String = String(localized: "Write"),
        prompt: JournalPrompt,
        initialText: String,
        onDraftChanged: @escaping (String, Int?) -> Void,
        onSave: @escaping (String) async -> Bool
    ) {
        self.title = title
        self.prompt = prompt
        self.initialText = initialText
        self.onDraftChanged = onDraftChanged
        self.onSave = onSave
        _text = State(initialValue: initialText)
    }

    var body: some View {
        ComposerScaffold(
            title: title,
            titleDisplayMode: .inline,
            // Journal prose is the most obviously sensitive content in the
            // product and was rendering unredacted in the app switcher.
            isPrivacySensitive: true,
            identifier: "journal.text.composer"
        ) {
            JournalTextPromptSection(prompt: prompt, text: $text)
        } commit: {
            ComposerCommitBar(
                title: String(localized: "Save entry"),
                phase: commitPhase,
                isEnabled: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
                identifier: "journal.text.commit",
                action: commit
            )
        }
        .task(id: text) {
            do {
                try await Task.sleep(for: .milliseconds(250))
                // Not during a save: a late draft would outlive the entry.
                guard committed == false, isCommitting == false else { return }
                onDraftChanged(text, text.count)
            } catch {
                return
            }
        }
        .onDisappear {
            guard committed == false else { return }
            onDraftChanged(text, text.count)
        }
    }

    private var isCommitting: Bool {
        if case .running = commitPhase { return true }
        return false
    }

    private func commit() {
        guard case .running = commitPhase else {
            commitPhase = .running(progress: nil)
            // Leaving the field hands over a word still being composed; the
            // words are read after that.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            Task {
                try? await Task.sleep(for: JournalPageWriter.inputSettle)
                if await onSave(text) {
                    // Only now. Setting `committed` before the await would
                    // discard the draft on a failed save and lose the entry.
                    committed = true
                    commitPhase = .success(receipt: ComposerReceipt())
                    // A saved entry can still be edited or deleted, so it
                    // gets the commit haptic, not the completion burst.
                    Haptic.commit.play()
                    dismiss()
                } else {
                    commitPhase = .recoverableFailure(.init(
                        message: String(localized: "Couldn’t save entry. Your draft is kept."),
                        recovery: .retry
                    ))
                }
            }
            return
        }
    }
}

private struct JournalTextPromptSection: View {
    let prompt: JournalPrompt
    @Binding var text: String

    var body: some View {
        // The prompt title becomes the section header: prose on the canvas,
        // the control on clay.
        ComposerSection(
            prompt.title,
            footer: String(localized: "Drafts save as you type.")
        ) {
            ComposerField(
                String(localized: "Journal text"),
                prompt: String(localized: "Start writing…"),
                text: $text,
                shape: .prose(lineLimit: 6...24),
                identifier: "journal.text.body"
            )
        }
    }
}

// MARK: - Audio

struct JournalAudioCapture: View {
    enum Purpose { case journal, search }

    /// The entry "Add to entry" adds to.
    struct JoinableEntry {
        let startedAt: Date
        /// Returns whether the recording reached disk.
        let add: (String, TimeInterval) async -> Bool
    }

    let purpose: Purpose
    let onSave: (String, TimeInterval, String?) async -> Bool
    let onTranscription: (String, String?) async -> Void
    let onDiscard: (String) async -> Void
    let joinableEntry: JoinableEntry?

    @Environment(\.dismiss) private var dismiss
    @State private var recorder = JournalAudioRecorder()
    @State private var capturedURL: URL?
    @State private var capturedDuration: TimeInterval = 0
    @State private var transcribes: Bool
    @State private var isTranscribing = false
    @State private var showsConsent = false
    /// The words as last stored, and the same words while they are corrected.
    @State private var transcription: String?
    @State private var editedTranscription = ""
    @State private var manualTranscription = ""
    @State private var processingState: JournalMediaAttachment.ProcessingState = .ready
    @State private var didPersist = false
    @State private var commitPhase: LifeBoardComposerPhase = .idle

    init(
        purpose: Purpose = .journal,
        onSave: @escaping (String, TimeInterval, String?) async -> Bool,
        onTranscription: @escaping (String, String?) async -> Void = { _, _ in },
        onDiscard: @escaping (String) async -> Void = { _ in },
        joinableEntry: JoinableEntry? = nil
    ) {
        self.purpose = purpose
        self.onSave = onSave
        self.onTranscription = onTranscription
        self.onDiscard = onDiscard
        self.joinableEntry = joinableEntry
        _transcribes = State(initialValue: purpose == .search)
    }

    var body: some View {
        ComposerScaffold(
            title: purpose == .search ? String(localized: "Voice search") : String(localized: "Voice entry"),
            subtitle: purpose == .search
                ? String(localized: "The recording is deleted after search.")
                : String(localized: "Only the transcript syncs, not the audio."),
            cancelTitle: didPersist ? String(localized: "Done") : String(localized: "Cancel"),
            titleDisplayMode: .inline,
            isPrivacySensitive: purpose == .journal,
            identifier: "journal.audio.composer",
            // A swipe-down mid-recording used to drop the audio silently.
            isDismissBlocked: recorder.isRecording,
            onCancel: { if didPersist == false { recorder.cancel() } }
        ) {
            // Gone once saved: a second recording would be a second entry.
            if didPersist == false {
                JournalAudioRecorderSection(
                    recorder: recorder,
                    capturedURL: capturedURL,
                    onToggle: toggleRecording
                )
            }
            JournalAudioTranscriptionSection(
                isTranscribing: isTranscribing,
                hasTranscription: transcription != nil,
                text: $editedTranscription
            )
            if processingState == .transcriptionFailed {
                JournalAudioRecoverySection(
                    purpose: purpose,
                    manualTranscription: $manualTranscription,
                    onRetry: { Task { await retryTranscription() } },
                    onUseText: { Task { await saveManualTranscription() } },
                    onKeepAudio: { dismiss() },
                    onDiscard: { Task { await discardRecording() } }
                )
            }
            if purpose == .journal, didPersist == false {
                if let joinableEntry, capturedURL != nil {
                    JournalAudioJoinSection(startedAt: joinableEntry.startedAt, isDisabled: isSaving) {
                        Task { await save(to: joinableEntry) }
                    }
                }
                JournalAudioOptionsSection(
                    transcribes: $transcribes,
                    isDisabled: recorder.isRecording,
                    onRequestConsent: { showsConsent = true }
                )
            }
        } commit: {
            ComposerCommitBar(
                title: commitTitle,
                phase: commitPhase,
                isEnabled: capturedURL != nil && isTranscribing == false && (didPersist == false || transcription != nil),
                identifier: "journal.audio.commit",
                action: commit
            )
        }
        // Every way out keeps a corrected transcript.
        .onDisappear(perform: keepCorrectedTranscription)
        .alert("Transcribe audio?", isPresented: $showsConsent) {
            Button("Continue") {
                UserDefaults.standard.set(true, forKey: "lifeboard.journal.speech_consent.v1")
                transcribes = true
            }
            Button("Not now", role: .cancel) { transcribes = false }
        } message: {
            Text("Apple’s speech recognition may process this recording. You can keep audio without text.")
        }
    }

    private var commitTitle: String {
        if purpose == .search { return String(localized: "Search journal") }
        return didPersist ? String(localized: "Save text") : String(localized: "Save entry")
    }

    private var isSaving: Bool {
        if case .running = commitPhase { return true }
        return false
    }

    private func commit() {
        if didPersist { dismiss() } else { Task { await save() } }
    }

    private func keepCorrectedTranscription() {
        guard didPersist, let transcription, let capturedURL, editedTranscription != transcription else { return }
        let path = JournalAudioFiles.relativePath(for: capturedURL)
        let corrected = editedTranscription
        Task { await onTranscription(path, corrected) }
    }

    private func toggleRecording() {
        if purpose == .search && Self.hasSpeechConsent == false {
            showsConsent = true
            return
        }
        if recorder.isRecording {
            if let result = recorder.stop() {
                capturedURL = result.url
                capturedDuration = result.duration
            }
        } else {
            Task { await recorder.start() }
        }
    }

    private func save(to entry: JoinableEntry? = nil) async {
        guard let capturedURL, isSaving == false else { return }
        commitPhase = .running(progress: nil)
        let path = JournalAudioFiles.relativePath(for: capturedURL)
        if purpose == .journal {
            processingState = .queued
            let saved: Bool
            if let entry {
                saved = await entry.add(path, capturedDuration)
            } else {
                saved = await onSave(path, capturedDuration, nil)
            }
            guard saved else {
                // The *save* failed, not the transcription. Reporting this as
                // `.transcriptionFailed` sent the person to a manual-transcript
                // recovery flow for a problem that had nothing to do with it.
                commitPhase = .recoverableFailure(.init(
                    message: String(localized: "Couldn’t save recording. It’s kept on this device."),
                    recovery: .retry
                ))
                return
            }
            didPersist = true
            commitPhase = .success(receipt: ComposerReceipt())
            Haptic.commit.play()
            guard transcribes else { dismiss(); return }
            await transcribeSavedAudio(capturedURL, path: path)
        } else {
            await transcribeSearchAudio(capturedURL, path: path)
        }
    }

    private func transcribeSavedAudio(_ url: URL, path: String) async {
        processingState = .transcribing
        isTranscribing = true
        let result = await JournalSpeechTranscriber().transcribe(url)
        isTranscribing = false
        guard let result, result.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty == false else {
            processingState = .transcriptionFailed
            return
        }
        await onTranscription(path, result)
        // Stored already; it stays up to be read and corrected.
        editedTranscription = result
        transcription = result
        processingState = .transcriptionComplete
        commitPhase = .idle
    }

    private func transcribeSearchAudio(_ url: URL, path: String) async {
        processingState = .transcribing
        isTranscribing = true
        let result = await JournalSpeechTranscriber().transcribe(url)
        isTranscribing = false
        guard let result, result.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty == false else {
            processingState = .transcriptionFailed
            commitPhase = .idle
            return
        }
        transcription = result
        processingState = .transcriptionComplete
        _ = await onSave(path, capturedDuration, result)
        dismiss()
    }

    private func retryTranscription() async {
        guard let capturedURL else { return }
        let path = JournalAudioFiles.relativePath(for: capturedURL)
        if purpose == .journal {
            await transcribeSavedAudio(capturedURL, path: path)
        } else {
            await transcribeSearchAudio(capturedURL, path: path)
        }
    }

    private func saveManualTranscription() async {
        guard let capturedURL else { return }
        let text = manualTranscription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty == false else { return }
        let path = JournalAudioFiles.relativePath(for: capturedURL)
        processingState = .manualTranscription
        if purpose == .journal {
            await onTranscription(path, text)
        } else {
            _ = await onSave(path, capturedDuration, text)
        }
        dismiss()
    }

    private func discardRecording() async {
        guard let capturedURL else { return }
        let path = JournalAudioFiles.relativePath(for: capturedURL)
        processingState = .discarded
        if didPersist { await onDiscard(path) }
        else { try? JournalAudioFiles.delete(relativePath: path) }
        dismiss()
    }

    private static var hasSpeechConsent: Bool {
        UserDefaults.standard.bool(forKey: "lifeboard.journal.speech_consent.v1")
    }

    static func duration(_ interval: TimeInterval) -> String {
        String(format: "%02d:%02d", Int(interval) / 60, Int(interval) % 60)
    }
}

// MARK: - Audio sections

private struct JournalAudioRecorderSection: View {
    let recorder: JournalAudioRecorder
    let capturedURL: URL?
    let onToggle: () -> Void

    var body: some View {
        ComposerSection {
            VStack(spacing: 16) {
                Image(systemName: recorder.isRecording ? "waveform.circle.fill" : "mic.circle.fill")
                    .lifeboardFont(.heroDisplay)
                    .foregroundStyle(Color.lifeboard(.accentPrimary))
                    .symbolEffect(.pulse, isActive: recorder.isRecording)
                    .accessibilityHidden(true)

                // A genuinely live state, so it carries the live signature only
                // while something is actually happening.
                LiveStatePill(
                    label: recorder.isRecording ? String(localized: "Recording") : String(localized: "Microphone"),
                    value: recorder.isRecording
                        ? JournalAudioCapture.duration(recorder.duration)
                        : (capturedURL == nil ? String(localized: "Ready") : String(localized: "Recorded")),
                    symbol: "waveform",
                    isLive: recorder.isRecording,
                    accessibilityID: "journal.audio.live"
                )

                if let error = recorder.errorMessage {
                    Text(error)
                        .lifeboardFont(.caption1)
                        .foregroundStyle(Color.lifeboard(.statusDanger))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(action: onToggle) {
                    Label(
                        recorder.isRecording ? "Stop recording" : "Start recording",
                        systemImage: recorder.isRecording ? "stop.fill" : "mic.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                // Starting is the promoted action; once it is rolling, stopping
                // is not the thing to shout about.
                .buttonStyle(.lifeBoardClay(.well, cornerRadius: Radius.pill))
                .accessibilityIdentifier("journal.audio.record")
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct JournalAudioTranscriptionSection: View {
    let isTranscribing: Bool
    let hasTranscription: Bool
    @Binding var text: String

    var body: some View {
        if isTranscribing || hasTranscription {
            ComposerSection(String(localized: "Transcript")) {
                if isTranscribing {
                    ProgressView("Transcribing…")
                        .lifeboardFont(.caption1)
                }
                if hasTranscription {
                    ComposerField(
                        String(localized: "Transcript"),
                        text: $text,
                        shape: .prose(lineLimit: 3...12),
                        showsLabel: false,
                        identifier: "journal.audio.transcript"
                    )
                }
            }
        }
    }
}

/// Puts the recording in the day's latest entry instead of a new one.
private struct JournalAudioJoinSection: View {
    let startedAt: Date
    let isDisabled: Bool
    let onAdd: () -> Void

    private var time: String { startedAt.formatted(date: .omitted, time: .shortened) }

    var body: some View {
        ComposerSection {
            HStack(spacing: 12) {
                Text(time)
                    .lifeboardFont(.body)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
                Button("Add to entry", action: onAdd)
                    .buttonStyle(.lifeBoardChip)
                    .disabled(isDisabled)
                    .accessibilityValue(time)
                    .accessibilityIdentifier("journal.audio.addToEntry")
            }
        }
    }
}

private struct JournalAudioRecoverySection: View {
    let purpose: JournalAudioCapture.Purpose
    @Binding var manualTranscription: String
    let onRetry: () -> Void
    let onUseText: () -> Void
    let onKeepAudio: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        ComposerSection(
            String(localized: "Couldn’t transcribe"),
            detail: String(localized: "Your recording is kept.")
        ) {
            ComposerField(
                String(localized: "Transcript"),
                prompt: String(localized: "Transcript"),
                text: $manualTranscription,
                shape: .prose(lineLimit: 2...6),
                identifier: "journal.audio.manualTranscription"
            )
            HStack(spacing: 12) {
                Button("Try again", action: onRetry)
                    .buttonStyle(.lifeBoardChip)
                Button(purpose == .search ? "Use text" : "Save text", action: onUseText)
                    .buttonStyle(.lifeBoardChip)
                    .disabled(manualTranscription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if purpose == .journal {
                Button("Keep audio only", action: onKeepAudio)
                    .buttonStyle(.lifeBoardChip)
                DangerRow(
                    String(localized: "Discard recording"),
                    systemImage: "trash",
                    confirmationTitle: String(localized: "Discard this recording?"),
                    confirmationMessage: String(localized: "The audio will be deleted. This can’t be undone."),
                    confirmActionTitle: String(localized: "Discard"),
                    identifier: "journal.audio.discard",
                    perform: onDiscard
                )
            }
        }
    }
}

private struct JournalAudioOptionsSection: View {
    @Binding var transcribes: Bool
    let isDisabled: Bool
    let onRequestConsent: () -> Void

    var body: some View {
        ComposerSection {
            Toggle("Transcribe after recording", isOn: Binding(
                get: { transcribes },
                set: { enabled in
                    // Consent logic, not styling: intercept before enabling.
                    if enabled && UserDefaults.standard.bool(forKey: "lifeboard.journal.speech_consent.v1") == false {
                        onRequestConsent()
                    } else {
                        transcribes = enabled
                    }
                }
            ))
            .toggleStyle(.lifeBoardClay)
            .disabled(isDisabled)
            .accessibilityIdentifier("journal.audio.transcribes")
        }
    }
}
