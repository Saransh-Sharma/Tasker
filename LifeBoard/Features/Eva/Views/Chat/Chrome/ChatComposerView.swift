import SwiftUI

struct ChatComposerView: View {


    let identity: AssistantIdentitySnapshot

    let presentationMode: ChatPresentationMode

    let slashDraft: SlashCommandInvocation?

    let activeAttachments: [ThreadContextAttachmentRecord]

    let commandFeedback: String?

    let hasCurrentThread: Bool

    @Binding var prompt: String

    @FocusState.Binding var isPromptFocused: Bool

    @FocusState.Binding var isProjectFieldFocused: Bool

    let projectQuery: Binding<String>

    let commandSuggestions: [SlashCommandDescriptor]

    let starterPrompts: [EvaStarterPrompt]

    let isGenerationInFlight: Bool

    let canSubmit: Bool

    let llmCancelled: Bool

    let hasActivationAssistantReply: Bool

    let onOpenSlashPicker: () -> Void

    let onSelectStarterPrompt: (EvaStarterPrompt) -> Void

    let onSelectSuggestion: (SlashCommandDescriptor) -> Void

    let onCancelDraft: () -> Void

    let onRemoveAttachment: (ThreadContextAttachmentRecord) -> Void

    let onGenerate: () -> Void

    let onStop: () -> Void

    let onSubmitPrompt: () -> Void

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dynamicTypeSize) var dynamicTypeSize

    @State var structuredDeferredFeedback: String?
    @State var dictationController = UniversalDictationController()
    @State var dictationSelection: TextSelection?
    @State private var reviewingTask = false
    @AppStorage("eva.provider.preference.v1") private var taskProvider = "cloud"

    @ViewBuilder
    var taskScopeButton: some View {
        if !isActivationPresentation, !isGenerationInFlight, slashDraft == nil, !isStructuredDictationActive {
            let local = taskProvider == "offline"
            Button {
                isPromptFocused = false
                reviewingTask = true
            } label: {
                Image(systemName: local ? "iphone" : "checklist")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("eva.scope.oneTask")
            .accessibilityLabel(local ? "This device · Ask about one task" : "Cloud · Ask about one task")
            .help("Ask about one task")
        }
    }

    var body: some View {
        // Was gated on `#available(iOS 26.0, *)`; the deployment target is
        // 26.0, so the ungrouped fallback was unreachable.
        GlassEffectContainer(spacing: Theme.Spacing.xs) {
            composerContent
        }
        .sheet(isPresented: $reviewingTask) {
            EvaTaskPermissionSheet(draft: prompt)
        }
    }

    @ViewBuilder
    private var composerContent: some View {
        if V2FeatureFlags.evaStructuredComposer && isActivationPresentation == false {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if shouldShowComposerSuggestionStrip {
                    composerSuggestionStrip
                }
                structuredComposer
                    .lifeBoardGlassIdentity(.evaComposer)
            }
        } else {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if activeAttachments.isEmpty == false {
                activeAttachmentRow
            }

            if let slashDraft {
                commandDraftRow(slashDraft)
            }

            if let commandFeedback, !commandFeedback.isEmpty {
                Text(commandFeedback)
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard(.statusDanger))
                    .padding(.horizontal, Theme.Spacing.md)
                    .accessibilityIdentifier("chat.command_feedback")
                    .transition(.opacity)
            }

            if isActivationPresentation {
                Text(activationConfiguration?.helperCopy ?? String(localized: "Type / to see commands."))
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .padding(.horizontal, Theme.Spacing.md)
                    .accessibilityIdentifier("chat.activation.slash_helper")
            }

            if shouldShowComposerSuggestionStrip {
                composerSuggestionStrip
            }

            HStack(alignment: .bottom, spacing: 0) {
                slashButton

                TextField(composerPlaceholder, text: $prompt, prompt: Text(composerPlaceholder).foregroundColor(Color(SemanticColorTokens.inkSecondary)), axis: .vertical)
                    .focused($isPromptFocused)
                    .textFieldStyle(.plain)
                    .font(.lifeboard(.body))
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .tint(EvaChatSunriseGlass.primary)
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.sm)
                    // Eva is prose: on the software keyboard Return breaks the
                    // line — a vertical-axis field never fires `onSubmit` for
                    // it — so the key says "return", not "send". Send, or
                    // ⌘Return on a hardware keyboard, sends.
                    .onSubmit(onSubmitPrompt)
                    .submitLabel(.return)
                #if os(iOS) || os(visionOS)
                    .frame(minHeight: 48)
                    .evaComposerKeyboardDismissal(isFocused: $isPromptFocused)
                #elseif os(macOS)
                    .frame(minHeight: 32)
                #endif

                taskScopeButton
                if isGenerationInFlight {
                    stopButton
                } else {
                    generateButton
                }
            }
        }
        #if os(iOS) || os(visionOS)
        .padding(.vertical, Theme.Spacing.sm)
        .padding(.horizontal, 2)
        .lifeBoardGlassSurface(cornerRadius: Theme.CornerRadius.bottomBar, interactive: true)
        .overlay {
            RoundedRectangle(cornerRadius: Theme.CornerRadius.bottomBar, style: .continuous)
                .stroke(EvaChatSunriseGlass.glassBorder, lineWidth: 1)
        }
        #elseif os(macOS)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.lifeboard(.surfaceSecondary))
        )
        #endif
        // A container, so its identifier names the composer instead of being
        // stamped onto every control in it (the slash button answered to
        // "chat.composer.container", not "chat.slash_button").
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.composer.container")
        .lifeBoardGlassIdentity(.evaComposer)
        .contentShape(Rectangle())
        .onTapGesture {
            isPromptFocused = true
        }
        }
    }
}

/// The keyboard's own way out of Eva.
///
/// Eva's composer can strand a user: the shell hides the compact dock while it
/// is focused (`FoundationCompactChromeVisibilityPolicy`), Eva is a stack root
/// so there is no back chevron behind it, and a vertical-axis `TextField`
/// spends its return key on a newline. The bar itself is the shared
/// `keyboardBar` (Done and VoiceOver escape); this keeps Eva's identifier
/// stable.
extension View {
    func evaComposerKeyboardDismissal(isFocused: FocusState<Bool>.Binding) -> some View {
        keyboardBar(isFocused: isFocused, doneIdentifier: "chat.composer.dismiss_keyboard")
    }
}

// MARK: - Suggestion rail

/// The starter prompts, as a rail that belongs to the composer.
///
/// They used to be the third element of the empty state's centred
/// `Spacer / card / chips / Spacer` stack, which meant the keyboard squeezed
/// them into the composer's top edge and they animated on their own timing —
/// they read as debris floating above the input rather than as part of it.
/// Hosting them inside the composer container makes them ride the keyboard with
/// the field they fill in, which is what every other chat surface does.
extension ChatComposerView {
    var shouldShowComposerSuggestionStrip: Bool {
        guard slashDraft == nil else { return false }
        // The empty state no longer carries its own carousel during activation,
        // so this rail is the only place the starters exist. Requiring a thread
        // would have hidden them exactly when they are most useful.
        guard hasCurrentThread || isActivationPresentation else { return false }
        guard prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }

        if isActivationPresentation,
           activationConfiguration?.collapsesCoachingAfterFirstAssistantReply == true,
           hasActivationAssistantReply {
            return false
        }

        return true
    }

    var composerSuggestionStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.xs) {
                if isActivationPresentation {
                    ForEach(Array(activationStarterPrompts.enumerated()), id: \.element.id) { index, prompt in
                        suggestionChip(
                            icon: prompt.style == .slashCommand ? "command" : (prompt.isRecommended ? "star.fill" : "sparkle"),
                            title: prompt.title,
                            isEmphasized: prompt.isRecommended,
                            accessibilityLabel: "Send \(prompt.title)",
                            action: { onSelectStarterPrompt(prompt) }
                        )
                        // Applied here rather than inside `suggestionChip`: the
                        // identifier gate inventories the literal argument of
                        // `.accessibilityIdentifier`, so threading it through a
                        // parameter would drop these from the pinned contract.
                        .accessibilityIdentifier("chat.activation.composer_starter.\(prompt.id)")
                        .enhancedStaggeredAppearance(index: index)
                    }
                } else {
                    suggestionChip(
                        icon: "sparkle",
                        title: dayOverviewStarterPrompt.title,
                        isEmphasized: true,
                        accessibilityLabel: "Send \(dayOverviewStarterPrompt.title)",
                        action: { onSelectStarterPrompt(dayOverviewStarterPrompt) }
                    )
                    .accessibilityIdentifier("chat.command_composer_starter.\(dayOverviewStarterPrompt.id)")

                    ForEach(commandSuggestions, id: \.id) { descriptor in
                        suggestionChip(
                            icon: descriptor.id.icon,
                            title: descriptor.command,
                            isEmphasized: false,
                            accessibilityLabel: "Insert \(descriptor.command)",
                            action: { onSelectSuggestion(descriptor) }
                        )
                        .accessibilityIdentifier("chat.command_composer_suggestion.\(descriptor.id.rawValue)")
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.sm)
        }
        // A chip clipped flush against the container edge reads as broken text
        // rather than as more content. Fading the trailing edge says "scroll".
        // Only the gradient's alpha is used here; the colour is arbitrary.
        .mask(
            LinearGradient(
                stops: [
                    .init(color: Color.lifeboard(.bgCanvas), location: 0),
                    .init(color: Color.lifeboard(.bgCanvas), location: 0.9),
                    .init(color: Color.lifeboard(.bgCanvas).opacity(0), location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .transition(.opacity)
    }

    /// One capsule, two emphases.
    ///
    /// The recommended starter used to be a filled dark capsule, which read as
    /// the screen's primary action and competed with the send button beside it.
    /// Emphasis is carried by the stroke now, so the send button stays the only
    /// filled control in the composer.
    @ViewBuilder
    func suggestionChip(
        icon: String,
        title: String,
        isEmphasized: Bool,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.lifeboard(.caption2))
                Text(title)
                    .font(.lifeboard(.caption1))
                    .lineLimit(1)
            }
            .foregroundStyle(EvaChatSunriseGlass.primary)
            .padding(.horizontal, Theme.Spacing.md)
            .frame(minHeight: 44)
            .background(EvaChatSunriseGlass.assistantSurface)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(
                        isEmphasized ? EvaChatSunriseGlass.primary : EvaChatSunriseGlass.assistantBorder,
                        lineWidth: isEmphasized ? 1.5 : 1
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .lifeboardPressFeedback()
    }
}

extension ChatComposerView {
    var generateButton: some View {
        Button {
            Haptic.pick.play()
            onGenerate()
        } label: {
            Image(systemName: "arrow.up")
                .font(.subheadline.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(canSubmit ? Color.lifeboard(.accentOnPrimary) : Color.lifeboard(.textQuaternary))
            #if os(iOS) || os(visionOS)
                .frame(width: 32, height: 32)
            #else
                .frame(width: 24, height: 24)
            #endif
                .background(
                    Circle()
                        .fill(canSubmit ? EvaChatSunriseGlass.primary : EvaChatSunriseGlass.glassFill.opacity(0.68))
                )
                // The drawn circle stays 32pt; the target around it is 44.
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(!canSubmit)
        // Return is a newline in Eva, so a hardware keyboard sends with ⌘Return.
        .keyboardShortcut(.return, modifiers: .command)
        // VoiceOver read the SF Symbol's name, "Up Arrow", because the button
        // had no label of its own.
        .accessibilityLabel("Send")
        .accessibilityIdentifier("chat.send_button")
        #if os(iOS) || os(visionOS)
            .padding(.trailing, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xs)
        #else
            .padding(.trailing, Theme.Spacing.sm)
            .padding(.bottom, Theme.Spacing.sm)
        #endif
        .lifeBoardMotion(.controlMorph, value: canSubmit)
        #if os(macOS) || os(visionOS)
        .buttonStyle(.plain)
        #endif
        .lifeboardPressFeedback()
    }

    var stopButton: some View {
        Button(action: onStop) {
            Image(systemName: "stop.fill")
                .font(.caption.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(Color.lifeboard(.accentOnPrimary))
            #if os(iOS) || os(visionOS)
                .frame(width: 32, height: 32)
            #else
                .frame(width: 24, height: 24)
            #endif
                .background(
                    Circle()
                        .fill(Color.lifeboard(.statusDanger))
                )
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(llmCancelled)
        .accessibilityLabel("Stop response")
        .accessibilityIdentifier("chat.stop_button")
        #if os(iOS) || os(visionOS)
            .padding(.trailing, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xs)
        #else
            .padding(.trailing, Theme.Spacing.sm)
            .padding(.bottom, Theme.Spacing.sm)
        #endif
        #if os(macOS) || os(visionOS)
        .buttonStyle(.plain)
        #endif
        .lifeboardPressFeedback()
    }
}

/// Review happens in a separate draft. Closing the sheet leaves both the
/// composer and the conversation untouched, even after a failed request.
private struct EvaTaskPermissionSheet: View {
    typealias Source = EvaSingleTaskQuestion.Source
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @AppStorage("currentModelName") private var modelName: String?
    @AppStorage("eva.provider.preference.v1") private var providerName = "cloud"
    @State private var sources: [Source]?
    @State private var search = ""
    @State private var selected: Source?
    @State private var question: String
    @State private var preview: EvaSingleTaskQuestion?
    @State private var result: String?
    @State private var failure: String?
    @State private var running: Task<Void, Never>?
    @State private var run = UUID()
    @State private var refresh = UUID()

    init(draft: String) {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        _question = State(initialValue: trimmed.isEmpty ? String(localized: "What’s one useful next step?") : trimmed)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let selected {
                    review(selected)
                } else {
                    sourceList
                }
            }
            .navigationTitle("Ask about one task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(result == nil ? "Cancel" : "Done") {
                        stop()
                        dismiss()
                    }
                }
            }
        }
        .privacySensitive()
        .onChange(of: providerName) { _, _ in invalidate() }
        .onChange(of: modelName) { _, _ in invalidate() }
        .onChange(of: EvaDeliveryAuthority.current) { _, _ in invalidate() }
        .onChange(of: scene) { _, phase in
            guard phase != .active else { return }
            stop()
            selected = nil
            sources = nil
        }
        .onDisappear { stop() }
        .task(id: refresh) {
            do {
                let rows = try await Source.openTasks()
                try Task.checkCancellation()
                sources = rows
            } catch is CancellationError {
                return
            } catch {
                sources = []
                failure = String(localized: "Couldn’t read tasks.")
            }
        }
        .onChange(of: scene) { _, phase in
            if phase == .active { refresh = UUID() }
        }
    }

    private var sourceList: some View {
        List {
            if let failure {
                Section {
                    Text(failure)
                    Button("Try again") {
                        self.failure = nil
                        sources = nil
                        refresh = UUID()
                    }
                }
            }
            if let sources {
                let filtered = sources.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
                if filtered.isEmpty, failure == nil {
                    Text(search.isEmpty ? "No open tasks" : "No matching tasks")
                }
                ForEach(filtered) { task in
                    Button {
                        failure = nil
                        selected = task
                    } label: {
                        Text(task.title).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                }
            } else {
                ProgressView("Reading tasks")
            }
        }
        .searchable(text: $search, prompt: "Search open tasks")
    }

    private func review(_ task: Source) -> some View {
        Form {
            Section("Task") {
                Text(task.title)
                if running == nil {
                    Button("Choose another task") {
                        stop()
                        failure = nil
                        selected = nil
                        refresh = UUID()
                    }
                }
            }
            if let result {
                Section("Eva") {
                    Text(verbatim: result).textSelection(.enabled)
                }
            } else if let preview {
                Section(providerName == "offline" ? "This device" : "Cloud message") {
                    Text(verbatim: preview.reviewedText)
                    Text("Other tasks, notes, Journal, saved memory and chat history stay out.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if running != nil {
                        ProgressView("Asking Eva")
                        Button("Stop") { stop() }
                    } else {
                        Button(providerName == "offline" ? "Ask on this device" : "Send to cloud") {
                            ask(preview)
                        }
                        .accessibilityIdentifier("eva.scope.confirm")
                        Button("Edit question") { stop() }
                    }
                }
            } else {
                Section("Question") {
                    TextField("Ask Eva", text: $question, axis: .vertical).lineLimit(1...6)
                    Button(providerName == "offline" ? "Review on this device" : "Review cloud message") {
                        failure = nil
                        preview = EvaSingleTaskQuestion(
                            source: task, question: question.trimmingCharacters(in: .whitespacesAndNewlines),
                            authority: .current
                        )
                    }
                    .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("eva.scope.review")
                }
            }
            if let failure {
                Text(failure).foregroundStyle(.secondary)
            }
        }
    }

    private func ask(_ request: EvaSingleTaskQuestion) {
        guard running == nil else { return }
        let token = UUID()
        run = token
        failure = nil
        running = Task { @MainActor in
            defer { if token == run { running = nil } }
            do {
                let answer = try await request.ask(localModel: modelName)
                guard token == run, !Task.isCancelled, request.authority == .current else { return }
                result = answer
            } catch {
                guard token == run, !Task.isCancelled else { return }
                preview = nil
                failure = String(localized: "Couldn’t answer. Check the selected task and Eva access.")
            }
        }
    }

    private func stop() {
        run = UUID()
        running?.cancel()
        running = nil
        preview = nil
        result = nil
    }

    private func invalidate() {
        stop()
        failure = String(localized: "Eva access changed. Review again.")
    }
}
