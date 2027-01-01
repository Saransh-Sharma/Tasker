import SwiftData
import SwiftUI

struct LLMSettingsView: View {
    @EnvironmentObject var appManager: AppManager
    @Environment(\.dismiss) private var dismiss
    @Environment(LLMEvaluator.self) var llm
    @Environment(\.lifeboardTokens) private var tokens
    @Environment(\.lifeboardLayoutClass) private var layoutClass

    @Binding var currentThread: Thread?
    var showsCloseButton: Bool = false
    @StateObject private var assistantIdentity = AssistantIdentityModel()
    @State private var cloudAccount = EvaCloudAccountState.shared
    @AppStorage("eva.cloud.migration.notice.dismissed.v1") private var dismissedCloudMigrationNotice = false

    private var spacing: SemanticSpacingTokens {
        tokens.spacing
    }

    private var heroItems: [SettingsStatusDescriptor] {
        [
            SettingsStatusDescriptor(
                id: "model",
                title: String(localized: "Model"),
                value: appManager.compactModelDisplayName(appManager.currentModelName ?? ""),
                systemImage: "brain.head.profile",
                tone: .accent
            ),
            SettingsStatusDescriptor(
                id: "memory",
                title: String(localized: "Memory"),
                value: memorySummary,
                systemImage: "person.text.rectangle.fill",
                tone: memoryItemCount == 0 ? .neutral : .accent
            ),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                SettingsHeroCard(
                    eyebrow: assistantIdentity.snapshot.displayName,
                    title: String(localized: "Plan with \(assistantIdentity.snapshot.displayName)"),
                    subtitle: "",
                    statusItems: heroItems
                )
                .padding(.horizontal, spacing.screenHorizontal)
                .padding(.top, spacing.s16)

                evaIdentityCard
                    .padding(.horizontal, spacing.screenHorizontal)
                    .padding(.top, spacing.s12)

                if layoutClass == .padRegular || layoutClass == .padExpanded {
                    padContent
                } else {
                    phoneContent
                }

                footer
            }
            .padding(.bottom, spacing.s24)
        }
        .background { FeatureScenicCanvas(.evaConversation) }
        .navigationTitle(assistantIdentity.snapshot.displayName)
        .accessibilityIdentifier("llmSettings.view")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if showsCloseButton {
                #if os(iOS) || os(visionOS)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("llmSettings.doneButton")
                }
                #elseif os(macOS)
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
                #endif
            }
        }
    }

    private var evaIdentityCard: some View {
        SurfaceCard {
            HStack(alignment: .center, spacing: spacing.s12) {
                EvaMascotView(placement: .settingsIdentity, size: .inline)
                VStack(alignment: .leading, spacing: spacing.s4) {
                    Text("\(assistantIdentity.snapshot.displayName) profile")
                        .font(.lifeboard(.headline))
                        .foregroundStyle(Color.lifeboard(.textPrimary))
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityIdentifier("llmSettings.evaIdentity.card")
    }

    private var phoneContent: some View {
        VStack(spacing: 0) {
            cloudSection(baseIndex: 1)
            behaviorSection(baseIndex: 3)
            modelsSection(baseIndex: 6)
            privacySection(baseIndex: 8)
        }
    }

    private var padContent: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: spacing.sectionGap) {
                VStack(spacing: 0) {
                    cloudSection(baseIndex: 1, includeHorizontalPadding: false)
                    behaviorSection(baseIndex: 3, includeHorizontalPadding: false)
                }
                .frame(maxWidth: 560, alignment: .top)

                VStack(spacing: 0) {
                    modelsSection(baseIndex: 6, includeHorizontalPadding: false)
                    privacySection(baseIndex: 8, includeHorizontalPadding: false)
                }
                .frame(maxWidth: 560, alignment: .top)
            }
            .padding(.horizontal, spacing.screenHorizontal)
        }
    }

    private func cloudSection(baseIndex: Int, includeHorizontalPadding: Bool = true) -> some View {
        VStack(spacing: 0) {
            SettingsSectionHeader(
                title: String(localized: "Where Eva runs"),
                subtitle: String(localized: "Cloud is faster. This \(DeviceNoun.current) keeps data on device.")
            )
            .enhancedStaggeredAppearance(index: baseIndex)
            .padding(.top, spacing.sectionGap)

            if appManager.installedModels.isEmpty == false,
               cloudAccount.isAuthenticated == false,
               dismissedCloudMigrationNotice == false {
                SurfaceCard(active: true) {
                    VStack(alignment: .leading, spacing: spacing.s12) {
                        HStack(alignment: .top, spacing: spacing.s12) {
                            Image(systemName: "cloud.sun.fill")
                                .foregroundStyle(Color.lifeboard(.accentPrimary))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: spacing.s4) {
                                Text("Eva can run in the cloud")
                                    .font(.lifeboard(.headline))
                                    .foregroundStyle(Color.lifeboard(.textPrimary))
                                Text("Your model still works. Cloud adds faster answers and voice.")
                                    .font(.lifeboard(.caption1))
                                    .foregroundStyle(Color.lifeboard(.textSecondary))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Button("Dismiss") { dismissedCloudMigrationNotice = true }
                            .font(.lifeboard(.button))
                            .foregroundStyle(Color.lifeboard(.accentPrimary))
                            .accessibilityIdentifier("llmSettings.cloudMigration.dismiss")
                    }
                }
                .accessibilityIdentifier("llmSettings.cloudMigration.notice")
                .padding(.horizontal, includeHorizontalPadding ? spacing.screenHorizontal : 0)
                .padding(.top, spacing.s12)
            }

            SurfaceCard(active: cloudAccount.canUseCloud) {
                NavigationLink {
                    EvaCloudSettingsView()
                } label: {
                    SettingsNavigationRow(
                        descriptor: SettingsDestinationDescriptor(
                            iconName: "cloud.fill",
                            title: String(localized: "Cloud"),
                            subtitle: "",
                            trailingStatus: cloudAccount.isAuthenticated ? String(localized: "Connected") : String(localized: "Off"),
                            inlineBadge: cloudAccount.quota.map { SettingsInlineBadge(title: String(localized: "\($0.remaining) left")) },
                            tone: cloudAccount.canUseCloud ? .success : .accent,
                            accessibilityIdentifier: "llmSettings.cloudEvaRow"
                        )
                    )
                }
                .buttonStyle(.plain)
            }
            .enhancedStaggeredAppearance(index: baseIndex + 1)
            .padding(.horizontal, includeHorizontalPadding ? spacing.screenHorizontal : 0)
            .padding(.top, spacing.s12)
        }
    }

    private func behaviorSection(baseIndex: Int, includeHorizontalPadding: Bool = true) -> some View {
        VStack(spacing: 0) {
            SettingsSectionHeader(
                title: String(localized: "Chat and memory"),
                subtitle: ""
            )
            .enhancedStaggeredAppearance(index: baseIndex)
            .padding(.top, spacing.sectionGap)

            VStack(spacing: spacing.cardStackVertical) {
                SurfaceCard {
                    NavigationLink {
                        ChatsSettingsView(currentThread: $currentThread)
                            .environmentObject(appManager)
                    } label: {
                        SettingsNavigationRow(
                            descriptor: SettingsDestinationDescriptor(
                                iconName: "text.bubble.fill",
                                title: String(localized: "Chat behavior"),
                                subtitle: String(localized: "Tone and style"),
                                trailingStatus: promptStatus,
                                inlineBadge: layoutClass == .phone ? SettingsInlineBadge(title: hapticsStatus) : nil,
                                tone: .accent,
                                accessibilityIdentifier: "llmSettings.chatsSettingsRow"
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }
                .enhancedStaggeredAppearance(index: baseIndex + 1)

                SurfaceCard(active: memoryItemCount > 0) {
                    NavigationLink {
                        LLMPersonalMemorySettingsView()
                    } label: {
                        SettingsNavigationRow(
                            descriptor: SettingsDestinationDescriptor(
                                iconName: "person.text.rectangle.fill",
                                title: String(localized: "Personal memory"),
                                subtitle: String(localized: "Goals, routines, and preferences"),
                                trailingStatus: memorySummary,
                                tone: .accent,
                                accessibilityIdentifier: "llmSettings.memorySettingsRow"
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }
                .enhancedStaggeredAppearance(index: baseIndex + 2)
            }
            .padding(.horizontal, includeHorizontalPadding ? spacing.screenHorizontal : 0)
            .padding(.top, spacing.s12)
        }
    }

    private func modelsSection(baseIndex: Int, includeHorizontalPadding: Bool = true) -> some View {
        VStack(spacing: 0) {
            SettingsSectionHeader(
                title: String(localized: "Models"),
                subtitle: ""
            )
            .enhancedStaggeredAppearance(index: baseIndex)
            .padding(.top, spacing.sectionGap)

            SurfaceCard {
                NavigationLink {
                    ModelsSettingsView()
                        .environmentObject(appManager)
                        .environment(llm)
                } label: {
                    SettingsNavigationRow(
                        descriptor: SettingsDestinationDescriptor(
                            iconName: "cpu.fill",
                            title: String(localized: "Models"),
                            subtitle: String(localized: "Download and switch models"),
                            trailingStatus: appManager.compactModelDisplayName(appManager.currentModelName ?? ""),
                            inlineBadge: appManager.installedModels.isEmpty ? SettingsInlineBadge(title: String(localized: "None installed")) : SettingsInlineBadge(title: String(localized: "\(appManager.installedModels.count) installed")),
                            tone: .accent,
                            accessibilityIdentifier: "llmSettings.modelsSettingsRow"
                        )
                    )
                }
                .buttonStyle(.plain)
            }
            .enhancedStaggeredAppearance(index: baseIndex + 1)
            .padding(.horizontal, includeHorizontalPadding ? spacing.screenHorizontal : 0)
            .padding(.top, spacing.s12)
        }
    }

    private func privacySection(baseIndex: Int, includeHorizontalPadding: Bool = true) -> some View {
        VStack(spacing: 0) {
            SettingsSectionHeader(
                title: String(localized: "Data & privacy"),
                subtitle: ""
            )
            .enhancedStaggeredAppearance(index: baseIndex)
            .padding(.top, spacing.sectionGap)

            SurfaceCard {
                NavigationLink {
                    LLMDataPrivacySettingsView(currentThread: $currentThread)
                } label: {
                    SettingsNavigationRow(
                        descriptor: SettingsDestinationDescriptor(
                            iconName: "trash.fill",
                            title: String(localized: "Data & privacy"),
                            subtitle: String(localized: "Delete chat history"),
                            trailingStatus: String(localized: "Chats"),
                            tone: .danger,
                            accessibilityIdentifier: "llmSettings.privacySettingsRow"
                        )
                    )
                }
                .buttonStyle(.plain)
            }
            .enhancedStaggeredAppearance(index: baseIndex + 1)
            .padding(.horizontal, includeHorizontalPadding ? spacing.screenHorizontal : 0)
            .padding(.top, spacing.s12)
        }
    }

    private var footer: some View {
        VStack(spacing: spacing.s4) {
            Text("Cloud sends only what you allow.")
                .font(.lifeboard(.caption2))
                .foregroundStyle(Color.lifeboard(.textQuaternary))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, spacing.s20)
    }

    private var promptStatus: String {
        appManager.systemPrompt == AppManager.defaultSystemPrompt ? String(localized: "Default") : String(localized: "Custom")
    }

    private var hapticsStatus: String {
        appManager.shouldPlayHaptics ? String(localized: "Haptics on") : String(localized: "Haptics off")
    }

    private var memoryItemCount: Int {
        EvaMemoryDefaultsStoreV3.load().statements.count
    }

    private var memorySummary: String {
        memoryItemCount == 0 ? String(localized: "Empty") : String(localized: "\(memoryItemCount) saved")
    }
}

#Preview {
    NavigationStack {
        LLMSettingsView(currentThread: .constant(nil), showsCloseButton: true)
            .environmentObject(AppManager())
            .environment(LLMEvaluator())
    }
}

struct LLMPersonalMemorySettingsView: View {
    @State private var store = EvaMemoryDefaultsStoreV3.load()
    @State private var candidateInbox = EvaMemoryCandidateDefaultsStore.load()
    @State private var excludedEvidence = EvaEvidenceExclusionStore.all()
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var adding = false
    @State private var category: EvaMemoryStatement.Section = .preferences
    @State private var words = ""
    @State private var clearing = false
    @State private var saveFailed = false
    @FocusState private var editingWords: Bool
    @Environment(\.lifeboardTokens) private var tokens
    @StateObject private var assistantIdentity = AssistantIdentityModel()

    private var spacing: SemanticSpacingTokens {
        tokens.spacing
    }

    private var hasSpace: Bool {
        store.statements.count < EvaMemoryStoreV3.maxStatements
    }

    private var savedSections: [EvaMemoryStatement.Section] {
        EvaMemoryStatement.Section.allCases.filter { !store.statements(in: $0).isEmpty }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing.cardStackVertical) {
                SettingsSectionHeader(
                    title: String(localized: "What \(assistantIdentity.snapshot.displayName) remembers"),
                    includeHorizontalPadding: false
                )
                memoryOverview
                if !candidateInbox.pending.isEmpty { pendingMemoryCard }
                ForEach(savedSections, id: \.self) { section in
                    memorySectionCard(section)
                }
                if !excludedEvidence.isEmpty { excludedEvidenceCard }
                if !store.isEmpty {
                    Button(role: .destructive) {
                        clearing = true
                    } label: {
                        Label("Clear memory", systemImage: "trash")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .confirmationDialog("Clear memory?", isPresented: $clearing, titleVisibility: .visible) {
                        Button("Clear memory", role: .destructive) {
                            store = EvaMemoryStoreV3()
                            persist()
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Every saved memory will be removed. Your chats will stay.")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, spacing.screenHorizontal)
            .padding(.top, spacing.s16)
            .padding(.bottom, spacing.s24)
            .privacySensitive()
        }
        .background { FeatureScenicCanvas(.evaConversation) }
        .navigationTitle("Personal memory")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(isPresented: $adding) { memoryEditor }
    }

    private var memoryOverview: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: spacing.s12) {
                if store.isEmpty {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 16))
                    layout {
                        FolioSidekick(size: 76).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: spacing.s4) {
                            Text("No saved memories")
                                .font(.lifeboard(.headline))
                            Text("Try “Keep my mornings free for writing.”")
                                .font(.lifeboard(.callout))
                                .foregroundStyle(Color.lifeboard(.textSecondary))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if hasSpace {
                    Button {
                        words = ""
                        category = .preferences
                        saveFailed = false
                        adding = true
                    } label: {
                        Label("Add memory", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.lifeBoardPrimaryCompact)
                    .accessibilityIdentifier("eva.memory.add")
                } else {
                    Text("Remove a memory to add another.")
                        .font(.lifeboard(.callout))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var memoryEditor: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Category", selection: $category) {
                        ForEach(EvaMemoryStatement.Section.allCases, id: \.self) { section in
                            Text(section.displayTitle).tag(section)
                        }
                    }
                    .accessibilityIdentifier("eva.memory.category")
                    TextField("What should I remember?", text: $words, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($editingWords)
                        .accessibilityIdentifier("eva.memory.draft")
                } footer: {
                    Text(category.supportingCopy)
                }
                if saveFailed {
                    Text("Couldn’t save this memory. Try again.")
                        .foregroundStyle(Color.lifeboard(.statusDanger))
                }
            }
            .privacySensitive()
            .navigationTitle("Add memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { adding = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveNewMemory() }
                        .disabled(!hasSpace || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("eva.memory.save")
                }
            }
            .onAppear { editingWords = true }
            .onChange(of: words) { _, newValue in
                saveFailed = false
                if newValue.count > EvaMemoryStoreV3.maxStatementCharacters {
                    words = String(newValue.prefix(EvaMemoryStoreV3.maxStatementCharacters))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func saveNewMemory() {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var next = EvaMemoryDefaultsStoreV3.load()
        let value = EvaMemoryStatement(section: category, text: text, provenance: .userStated)
        next.upsert(value)
        guard next.statements.contains(where: { $0.id == value.id }) else {
            saveFailed = true
            return
        }
        EvaMemoryDefaultsStoreV3.save(next)
        let saved = EvaMemoryDefaultsStoreV3.load()
        guard saved.statements.contains(where: { $0.id == value.id }) else {
            saveFailed = true
            return
        }
        store = saved
        words = ""
        adding = false
    }

    private var excludedEvidenceCard: some View {
        SettingsFieldCard(
            title: String(localized: "Hidden from Eva"),
            subtitle: String(localized: "Not used in Eva, Insights, or Home suggestions.")
        ) {
            VStack(alignment: .leading, spacing: spacing.s8) {
                ForEach(excludedEvidence) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.display)
                                .font(.lifeboard(.callout))
                            Text(item.kind.replacingOccurrences(of: "_", with: " ").capitalized)
                                .font(.lifeboard(.caption2))
                                .foregroundStyle(Color.lifeboard(.textTertiary))
                        }
                        Spacer()
                        Button("Use again") {
                            EvaEvidenceExclusionStore.restore(id: item.id)
                            excludedEvidence = EvaEvidenceExclusionStore.all()
                        }
                        .buttonStyle(.lifeBoardChip)
                    }
                }
            }
        }
    }

    private var pendingMemoryCard: some View {
        SettingsFieldCard(
            title: String(localized: "Suggestions"),
            subtitle: String(localized: "Unused until saved. Removed after 30 days.")
        ) {
            VStack(spacing: spacing.s12) {
                ForEach(candidateInbox.pending) { candidate in
                    VStack(alignment: .leading, spacing: spacing.s8) {
                        TextField("Suggested memory", text: candidateBinding(candidate.id), prompt: Text("Suggested memory").foregroundColor(Color(SemanticColorTokens.inkSecondary)), axis: .vertical)
                            .font(.lifeboard(.callout))
                            .lineLimit(2...4)
                        HStack {
                            Button("Save") { saveCandidate(candidate.id) }
                                .buttonStyle(.lifeBoardPrimaryCompact)
                                .disabled(!hasSpace || candidate.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            Button("Later") { deferCandidate(candidate.id) }
                                .buttonStyle(.bordered)
                            Button("Dismiss", role: .destructive) { dismissCandidate(candidate.id) }
                                .buttonStyle(.borderless)
                        }
                    }
                    .padding(spacing.s12)
                    .background(Color.lifeboard(.surfaceSecondary), in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    private func candidateBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { candidateInbox.pending.first(where: { $0.id == id })?.text ?? "" },
            set: { value in
                guard let index = candidateInbox.pending.firstIndex(where: { $0.id == id }) else { return }
                candidateInbox.pending[index].text = String(value.prefix(EvaMemoryStoreV3.maxStatementCharacters))
                EvaMemoryCandidateDefaultsStore.save(candidateInbox)
            }
        )
    }

    private func saveCandidate(_ id: UUID) {
        guard let candidate = candidateInbox.pending.first(where: { $0.id == id }) else { return }
        guard hasSpace, !candidate.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        store.upsert(EvaMemoryStatement(
            section: candidate.section,
            text: candidate.text,
            provenance: .inferredCandidate
        ))
        candidateInbox.pending.removeAll { $0.id == id }
        persist()
        EvaMemoryCandidateDefaultsStore.save(candidateInbox)
    }

    private func deferCandidate(_ id: UUID) {
        candidateInbox.deferCandidate(id: id)
        EvaMemoryCandidateDefaultsStore.save(candidateInbox)
    }

    private func dismissCandidate(_ id: UUID) {
        candidateInbox.dismiss(id: id)
        EvaMemoryCandidateDefaultsStore.save(candidateInbox)
    }

    private func memorySectionCard(_ section: EvaMemoryStatement.Section) -> some View {
        SettingsFieldCard(
            title: section.displayTitle,
            subtitle: section.supportingCopy
        ) {
            VStack(alignment: .leading, spacing: spacing.s12) {
                ForEach(store.statements(in: section)) { entry in
                    EvaMemoryRow(
                        entry: entry,
                        text: binding(for: section, entryID: entry.id),
                        onForgetAfter: { choice in
                            store.setForgetAfter(choice, id: entry.id)
                            persist()
                        },
                        onDelete: { deleteEntry(for: section, entryID: entry.id) }
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func binding(for section: EvaMemoryStatement.Section, entryID: UUID) -> Binding<String> {
        Binding(
            get: {
                store.statements.first(where: { $0.id == entryID })?.text ?? ""
            },
            set: { newValue in
                store.edit(id: entryID, text: newValue)
                persist()
            }
        )
    }

    private func deleteEntry(for section: EvaMemoryStatement.Section, entryID: UUID) {
        store.remove(id: entryID)
        persist()
    }

    private func persist() {
        EvaMemoryDefaultsStoreV3.save(store)
    }
}

struct LLMDataPrivacySettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.lifeboardLayoutClass) private var layoutClass
    @Environment(\.lifeboardTokens) private var tokens

    @State private var deleteAllChats = false
    @StateObject private var assistantIdentity = AssistantIdentityModel()
    @Binding var currentThread: Thread?

    private var spacing: SemanticSpacingTokens {
        tokens.spacing
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                SettingsSectionHeader(
                    title: String(localized: "Data & privacy"),
                    subtitle: ""
                )
                .padding(.top, spacing.s16)

                SettingsDangerZoneCard(
                    title: String(localized: "Delete all chats"),
                    subtitle: String(localized: "Removes every chat from \(DeviceNoun.this)."),
                    buttonTitle: String(localized: "Delete all chats"),
                    accessibilityIdentifier: "llmSettings.deleteAllChatsButton",
                    // Presents its own confirmation below.
                    confirmsBeforeAction: false
                ) {
                    deleteAllChats = true
                }
                .padding(.horizontal, spacing.screenHorizontal)
                .padding(.top, spacing.s12)
            }
            .padding(.bottom, spacing.s24)
        }
        .background { FeatureScenicCanvas(.evaConversation) }
        .navigationTitle("Data & privacy")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .alert("Delete all chats?", isPresented: $deleteAllChats) {
            Button("Cancel", role: .cancel) {
                deleteAllChats = false
            }
            Button("Delete all chats", role: .destructive) {
                deleteChats()
            }
        } message: {
            Text("Every chat on \(DeviceNoun.this) is removed. This can’t be undone.")
        }
    }

    private func deleteChats() {
        Task { @MainActor in
            do {
                let messages = try modelContext.fetch(FetchDescriptor<Message>())
                for message in messages where message.role == .assistant {
                    let renderModel = ChatMessageRenderModel(message: message)
                    if let answer = renderModel.answerText,
                       answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                        await EvaSpokenOutputController.shared.deleteCachedSpeech(for: answer)
                    }
                }
                currentThread = nil
                try modelContext.delete(model: Thread.self)
                try modelContext.delete(model: Message.self)
                try modelContext.save()
            } catch {
                logError("Failed to delete chats.")
            }
        }
    }
}

private extension LLMPersonalMemorySection {
    var displayTitle: String {
        switch self {
        case .preferences:
            return String(localized: "Preferences")
        case .routines:
            return String(localized: "Routines")
        case .currentGoals:
            return String(localized: "Current goals")
        }
    }

    var supportingCopy: String {
        switch self {
        case .preferences:
            return String(localized: "Likes, dislikes, and defaults.")
        case .routines:
            return String(localized: "Recurring patterns.")
        case .currentGoals:
            return String(localized: "Priorities to keep in view.")
        }
    }

    var emptyStateCopy: String {
        switch self {
        case .preferences:
            return String(localized: "No preferences yet")
        case .routines:
            return String(localized: "No routines yet")
        case .currentGoals:
            return String(localized: "No goals yet")
        }
    }

    var placeholderText: String {
        switch self {
        case .preferences:
            return String(localized: "Short, direct plans")
        case .routines:
            return String(localized: "Sunday weekly review")
        case .currentGoals:
            return String(localized: "Ship the April release")
        }
    }
}
