import XCTest
import MLXLMCommon
@testable import LifeBoard

@MainActor
final class LLMModelRegistryTests: XCTestCase {
    private let unsupportedModelName = "unsupported/legacy-model"
    private let unsupportedModelNameTwo = "unsupported/legacy-model-2"
    private let qwenPointSixName = "mlx-community/Qwen3-0.6B-4bit"
    private let qwenOptiQName = "mlx-community/Qwen3.5-0.8B-OptiQ-4bit"
    private let qwenNexVeridianName = "NexVeridian/Qwen3.5-0.8B-4bit"
    private let qwenClaudeDistilledName = "Jackrong/MLX-Qwen3.5-0.8B-Claude-4.6-Opus-Reasoning-Distilled-4bit"
    private let bonsaiName = "prism-ml/Bonsai-1.7B-mlx-1bit"
    nonisolated(unsafe) private var originalContextStrategy: LLMChatContextStrategy = .bounded

    override func setUp() {
        super.setUp()
        originalContextStrategy = V2FeatureFlags.llmChatContextStrategy
    }

    override func tearDown() {
        V2FeatureFlags.llmChatContextStrategy = originalContextStrategy
        super.tearDown()
    }

    func testAvailableModelsContainsExpandedLocalModelCatalog() {
        let modelNames = ModelConfiguration.availableModels.map(\.name)
        XCTAssertEqual(
            modelNames,
            [
                qwenPointSixName,
                qwenOptiQName,
                qwenNexVeridianName,
                qwenClaudeDistilledName,
                bonsaiName
            ]
        )
    }

    func testDefaultModelIsQwenPointSix() {
        XCTAssertEqual(ModelConfiguration.defaultModel.name, qwenPointSixName)
    }

    func testOptiQModelMetadataIsExposed() throws {
        let model = try XCTUnwrap(ModelConfiguration.getModelByName(qwenOptiQName))
        XCTAssertEqual(model.displayName, "Qwen3.5 0.8B OptiQ 4bit")
        XCTAssertEqual(model.onboardingBadgeTitle, "Smarter")
        XCTAssertEqual(model.modelType, .reasoning)
        XCTAssertGreaterThan(model.tokenBudget.taskContextTokens, ModelConfiguration.defaultModel.tokenBudget.taskContextTokens)
    }

    func testClaudeDistilledModelTracksRequestedSourceModel() throws {
        let model = try XCTUnwrap(ModelConfiguration.getModelByName(qwenClaudeDistilledName))
        XCTAssertEqual(model.sourceModelID, "Ishant06/Qwen3.5-0.8B-Claude-4.6-Opus-Reasoning-Distilled")
    }

    func testBonsaiMetadataUsesDedicatedBudgetAndTuning() throws {
        let model = try XCTUnwrap(ModelConfiguration.getModelByName(bonsaiName))

        XCTAssertEqual(model.displayName, "Bonsai 1.7B 1-bit")
        XCTAssertEqual(model.onboardingBadgeTitle, "Experimental")
        XCTAssertEqual(model.family, .bonsai)
        XCTAssertEqual(model.modelType, .reasoning)
        XCTAssertEqual(model.modelSize, Decimal(string: "0.27"))
        XCTAssertEqual(model.tokenBudget.inputTokens, 2_048)
        XCTAssertEqual(model.tokenBudget.reservedOutputTokens, 512)
        XCTAssertEqual(model.tokenBudget.systemPromptTokens, 256)
        XCTAssertEqual(model.tokenBudget.personalMemoryTokens, 128)
        XCTAssertEqual(model.tokenBudget.executiveContextTokens, 192)
        XCTAssertEqual(model.tokenBudget.taskContextTokens, 704)
        XCTAssertEqual(model.tokenBudget.slashContextTokens, 192)
        XCTAssertEqual(model.tokenBudget.historyMessageLimit, 8)
        XCTAssertEqual(model.chatTuningProfile.answerOnlyMaxRawTokens, 448)
        XCTAssertEqual(model.chatTuningProfile.thinkingMaxRawTokens, 896)
        XCTAssertEqual(model.chatTuningProfile.minAnswerTokensAfterAnswerPhase, 192)
        XCTAssertEqual(model.chatTuningProfile.maxVisibleCharacters, 4_000)
        XCTAssertEqual(model.chatTuningProfile.temperature, 0.5)
        XCTAssertEqual(model.chatTuningProfile.topP, 0.85)
        XCTAssertNil(model.chatTuningProfile.repetitionPenalty)
        XCTAssertEqual(model.chatTuningProfile.outputTokenStride, 16)
    }

    func testBonsaiUsesNoExtraStopTokens() throws {
        let model = try XCTUnwrap(ModelConfiguration.getModelByName(bonsaiName))

        XCTAssertTrue(model.extraEOSTokens.isEmpty)
    }

    func testCompatibilityReflectsCurrentRuntimeSupport() throws {
        for modelName in [
            qwenPointSixName,
            qwenOptiQName,
            qwenNexVeridianName,
            qwenClaudeDistilledName
        ] {
            let compatibility = LLMRuntimeSupportMatrix.compatibility(for: try XCTUnwrap(ModelConfiguration.getModelByName(modelName)))
            XCTAssertEqual(compatibility.availability, .supported)
            XCTAssertTrue(compatibility.canActivate)
        }

        let bonsaiCompatibility = LLMRuntimeSupportMatrix.compatibility(for: try XCTUnwrap(ModelConfiguration.getModelByName(bonsaiName)))
        XCTAssertEqual(bonsaiCompatibility.availability, .temporarilyUnavailable)
        XCTAssertFalse(bonsaiCompatibility.canActivate)
        XCTAssertEqual(bonsaiCompatibility.prepareFailureMessage, "Not supported in this version yet.")
    }

    func testPreferredActiveModelNamePrefersDefaultModelWhenBothAreInstalled() {
        XCTAssertEqual(
            AppManager.preferredActiveModelName(from: [qwenOptiQName, qwenPointSixName]),
            qwenPointSixName
        )
    }

    func testPreferredActiveModelNameUsesBestInstalledTextModelWhenDefaultMissing() {
        XCTAssertEqual(
            AppManager.preferredActiveModelName(from: [qwenOptiQName, qwenNexVeridianName]),
            qwenOptiQName
        )
    }

    func testPreferredActiveModelNameSkipsTemporarilyUnavailableModels() {
        XCTAssertEqual(
            AppManager.preferredActiveModelName(from: [bonsaiName, qwenPointSixName]),
            qwenPointSixName
        )
        XCTAssertNil(AppManager.preferredActiveModelName(from: [bonsaiName]))
    }

    func testResolvedBudgetUsesProvidedModelRatherThanDefaultModel() throws {
        let optiQBudget = LLMChatBudgets.active.resolved(for: try XCTUnwrap(ModelConfiguration.getModelByName(qwenOptiQName)))

        XCTAssertEqual(optiQBudget.maxPromptTokens, 1_920)
        XCTAssertEqual(optiQBudget.maxContextTokens, 520)
        XCTAssertEqual(optiQBudget.executiveContextTokens, 180)
        XCTAssertGreaterThan(optiQBudget.maxPromptTokens, ModelConfiguration.defaultModel.tokenBudget.inputTokens)
    }

    func testResolvedBudgetUsesDedicatedBonsaiTokenBudget() throws {
        let bonsaiBudget = LLMChatBudgets.active.resolved(for: try XCTUnwrap(ModelConfiguration.getModelByName(bonsaiName)))

        XCTAssertEqual(bonsaiBudget.maxPromptTokens, 2_048)
        XCTAssertEqual(bonsaiBudget.maxContextTokens, 704)
        XCTAssertEqual(bonsaiBudget.executiveContextTokens, 192)
    }

    func testAIChatModeRouterDoesNotMarkIdealSelectionAsFallback() {
        let route = AIChatModeRouter.route(
            for: .planMode,
            snapshot: AIRuntimeSnapshot(
                selectedModelName: nil,
                installedModels: [qwenOptiQName],
                availableMemoryGB: 8,
                userInterfaceIdiom: .phone
            )
        )

        XCTAssertEqual(route.selectedModelName, qwenOptiQName)
        XCTAssertFalse(route.usedFallback)
        XCTAssertNil(route.fallbackReason)
        XCTAssertFalse(route.shouldPromptDownload)
    }

    func testAIChatModeRouterDoesNotPromptDownloadWhenUnsupportedModelsAreAlreadyInstalled() {
        let route = AIChatModeRouter.route(
            for: .planMode,
            snapshot: AIRuntimeSnapshot(
                selectedModelName: nil,
                installedModels: [unsupportedModelName],
                availableMemoryGB: 8,
                userInterfaceIdiom: .phone
            )
        )

        XCTAssertNil(route.selectedModelName)
        XCTAssertFalse(route.shouldPromptDownload)
        XCTAssertEqual(route.bannerMessage, "Downloaded models don’t run on this device.")
    }

    func testAIChatModeRouterUsesGenericInstallBannerWhenNoModelsAreInstalled() {
        let route = AIChatModeRouter.route(
            for: .planMode,
            snapshot: AIRuntimeSnapshot(
                selectedModelName: nil,
                installedModels: [],
                availableMemoryGB: 8,
                userInterfaceIdiom: .phone
            )
        )

        XCTAssertTrue(route.shouldPromptDownload)
        XCTAssertEqual(route.bannerMessage, "Download a model to use Eva offline.")
    }

    func testAIChatModeRouterDisplayNameStripsProviderPrefixesCaseInsensitively() {
        XCTAssertEqual(AIChatModeRouter.displayName(for: "jackrong/Model"), "Model")
        XCTAssertEqual(AIChatModeRouter.displayName(for: "NEXVERIDIAN/Model"), "Model")
        XCTAssertEqual(AIChatModeRouter.displayName(for: "MLX-COMMUNITY/Model"), "Model")
        XCTAssertEqual(AIChatModeRouter.displayName(for: "PRISM-ML/Model"), "Model")
    }

    func testInstallCatalogGroupsTextModelsBySection() {
        let catalog = LocalModelInstallCatalog.make(
            installedModelNames: []
        )

        XCTAssertEqual(
            catalog.selectableModels.map(\.name),
            [qwenPointSixName, qwenOptiQName, qwenNexVeridianName, qwenClaudeDistilledName]
        )
        XCTAssertEqual(
            catalog.entries.first(where: { $0.model.name == bonsaiName })?.compatibility.availability,
            .temporarilyUnavailable
        )
        XCTAssertEqual(catalog.sections.first?.kind, .availableNow)
        XCTAssertEqual(catalog.sections.last?.kind, .additionalTextModels)
    }

    func testCompactModelDisplayNameSupportsBonsaiProviderPrefix() {
        let appManager = AppManager()

        XCTAssertEqual(appManager.compactModelDisplayName(bonsaiName), "bonsai 1.7B")
        XCTAssertEqual(appManager.compactModelDisplayName("PRISM-ML/Custom-Bonsai"), "custom-bonsai")
    }

    func testPersistedModelNormalizationRemovesUnsupportedLegacyModels() throws {
        let suiteName = "LLMModelRegistryTests.Legacy.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let applicationSupportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LLMModelRegistryTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: applicationSupportDirectory) }

        for modelName in [unsupportedModelName, unsupportedModelNameTwo] {
            let folderURL = try XCTUnwrap(
                LLMPersistedModelSelection.modelFolderURL(
                    for: modelName,
                    applicationSupportDirectory: applicationSupportDirectory
                )
            )
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        }

        LLMPersistedModelSelection.persistInstalledModels(
            [unsupportedModelName, qwenPointSixName, unsupportedModelNameTwo],
            defaults: defaults
        )
        defaults.set(unsupportedModelName, forKey: LLMPersistedModelSelection.currentModelKey)

        let state = LLMPersistedModelSelection.normalize(
            defaults: defaults,
            fileManager: .default,
            applicationSupportDirectory: applicationSupportDirectory
        )

        XCTAssertEqual(state, .init(installedModels: [qwenPointSixName], currentModelName: qwenPointSixName))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: LLMPersistedModelSelection.modelFolderURL(
                    for: unsupportedModelName,
                    applicationSupportDirectory: applicationSupportDirectory
                )?.path ?? ""
            )
        )
    }

    func testPersistedModelNormalizationRemovesOldMultimodalModelEntries() {
        let state = LLMPersistedModelSelection.normalizedState(
            installedModels: ["mlx-community/Qwen3.5-0.8B-MLX-4bit", qwenOptiQName, qwenPointSixName],
            currentModelName: "mlx-community/Qwen3.5-0.8B-MLX-4bit"
        )

        XCTAssertEqual(state.installedModels, [qwenOptiQName, qwenPointSixName])
        XCTAssertEqual(state.currentModelName, qwenPointSixName)
    }

    func testSmokeTesterClassifiesCatalogEntries() throws {
        for modelName in [
            qwenPointSixName,
            qwenOptiQName,
            qwenNexVeridianName,
            qwenClaudeDistilledName
        ] {
            XCTAssertEqual(
                LLMRuntimeSmokeTester.classify(model: try XCTUnwrap(ModelConfiguration.getModelByName(modelName))).status,
                .supported
            )
        }
        XCTAssertEqual(
            LLMRuntimeSmokeTester.classify(model: try XCTUnwrap(ModelConfiguration.getModelByName(bonsaiName))).status,
            .failed
        )
    }

    #if DEBUG
    func testSmokePinsOfflineModelWithoutWritingPreferences() throws {
        let suiteName = "LLMModelRegistryTests.Smoke.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let catalog = [qwenPointSixName, unsupportedModelName, qwenOptiQName, qwenOptiQName]
        LLMPersistedModelSelection.persistInstalledModels(catalog, defaults: defaults)
        defaults.set(qwenPointSixName, forKey: LLMPersistedModelSelection.currentModelKey)

        let matches = LLMDebugSmokeRunner.installedModels(defaults: defaults, requested: qwenOptiQName)
        XCTAssertEqual(matches.map(\.name), [qwenOptiQName])
        let runtime = EvaTurnRuntime.offline(model: try XCTUnwrap(matches.first), route: .debugSmoke)
        XCTAssertFalse(runtime.usesCloud)
        XCTAssertTrue(runtime.grants.isEmpty)
        XCTAssertEqual(runtime.modelName, qwenOptiQName)
        XCTAssertTrue(LLMDebugSmokeRunner.installedModels(defaults: defaults, requested: unsupportedModelName).isEmpty)
        XCTAssertEqual(LLMPersistedModelSelection.loadInstalledModels(defaults: defaults), catalog)
        XCTAssertEqual(defaults.string(forKey: LLMPersistedModelSelection.currentModelKey), qwenPointSixName)
    }

    func testSmokeMeasuresFirstCallbackAndRequiresCompleteSample() {
        let sample = LLMDebugSmokeRunner.Sample(start: 10)
        XCTAssertNil(sample.throughput(tokens: 1, end: 12))
        sample.firstToken(at: 9)
        XCTAssertNil(sample.firstTokenMs)
        sample.firstToken(at: 10.250)
        sample.firstToken(at: 10.500)
        XCTAssertEqual(sample.firstTokenMs, 250)
        XCTAssertNil(sample.throughput(tokens: 2, end: 10.1))
        XCTAssertNil(sample.throughput(tokens: 0, end: 12))
        XCTAssertEqual(sample.throughput(tokens: 30, end: 12), 15)
    }
    #endif

    func testSmokeTesterRunCapturesSuccessMetrics() async throws {
        let result = await LLMRuntimeSmokeTester.run(
            model: try XCTUnwrap(ModelConfiguration.getModelByName(qwenOptiQName))
        ) { _ in
            LLMRuntimeSmokeMetrics(
                firstTokenLatencyMs: 42,
                peakMemoryMB: 512,
                terminationReason: "stop_token",
                rawOutputPreview: "<｜Assistant｜>Focus on overdue work.",
                sanitizedOutputPreview: "Focus on overdue work.",
                sanitizationEmptiedNonEmptyRaw: false,
                fallbackShown: false
            )
        }

        XCTAssertEqual(result.status, .supported)
        XCTAssertEqual(result.firstTokenLatencyMs, 42)
        XCTAssertEqual(result.peakMemoryMB, 512)
        XCTAssertEqual(result.terminationReason, "stop_token")
        XCTAssertEqual(result.rawOutputPreview, "<｜Assistant｜>Focus on overdue work.")
        XCTAssertEqual(result.sanitizedOutputPreview, "Focus on overdue work.")
        XCTAssertEqual(result.sanitizationEmptiedNonEmptyRaw, false)
        XCTAssertEqual(result.fallbackShown, false)
        XCTAssertNil(result.errorDescription)
    }

    func testSmokeTesterRunClearsDiagnosticsOnFailure() async throws {
        struct SmokeFailure: LocalizedError {
            var errorDescription: String? { "probe failed" }
        }

        let result = await LLMRuntimeSmokeTester.run(
            model: try XCTUnwrap(ModelConfiguration.getModelByName(qwenPointSixName))
        ) { _ in
            throw SmokeFailure()
        }

        XCTAssertEqual(result.status, .failed)
        XCTAssertNil(result.terminationReason)
        XCTAssertNil(result.rawOutputPreview)
        XCTAssertNil(result.sanitizedOutputPreview)
        XCTAssertNil(result.sanitizationEmptiedNonEmptyRaw)
        XCTAssertNil(result.fallbackShown)
        XCTAssertEqual(result.errorDescription, "probe failed")
    }

    func testPromptHistoryRespectsTokenBudgetAndKeepsLatestSuffix() {
        V2FeatureFlags.llmChatContextStrategy = .bounded
        let thread = LifeBoard.Thread()
        let suffix = "LATEST_SUFFIX_SHOULD_SURVIVE"
        let oversizedContent = String(repeating: "x", count: 12_000) + suffix
        thread.messages.append(Message(role: .user, content: oversizedContent, thread: thread))

        let history = ModelConfiguration.defaultModel.getPromptHistory(
            thread: thread,
            systemPrompt: "System"
        )

        let totalTokens = history.reduce(0) { partial, item in
            partial + LLMTokenBudgetEstimator.estimatedTokenCount(for: item["content"] ?? "")
        }

        XCTAssertLessThanOrEqual(totalTokens, ModelConfiguration.defaultModel.tokenBudget.inputTokens)
        XCTAssertEqual(history.last?["role"], "user")
        XCTAssertTrue((history.last?["content"] ?? "").hasSuffix(suffix))
    }

    func testPromptHistoryDropsTemplateGarbage() {
        let thread = LifeBoard.Thread()
        thread.messages.append(Message(role: .assistant, content: "<end_of_turn><|im_end|>", thread: thread))

        let history = ModelConfiguration.defaultModel.getPromptHistory(
            thread: thread,
            systemPrompt: "System"
        )

        XCTAssertEqual(history.count, 1)
    }

    func testPromptHistoryIncludesSlashCommandSummary() {
        let thread = LifeBoard.Thread()
        let result = SlashCommandExecutionResult(
            commandID: .today,
            commandLabel: "/today",
            summary: "2 tasks need attention.",
            sections: [
                SlashCommandTaskSection(
                    id: "today",
                    title: "Due Today",
                    tasks: [
                        SlashCommandTaskItem(
                            taskID: UUID(),
                            title: "Review roadmap",
                            projectName: "Work",
                            dueDateISO: nil,
                            dueLabel: "today",
                            taskSnapshot: TaskDefinition(title: "Review roadmap", dueDate: Date(), isComplete: false)
                        )
                    ],
                    totalCount: 1
                )
            ],
            totalTaskCount: 1,
            generatedAtISO: Date().ISO8601Format()
        )
        let payload = AssistantCardPayload(
            cardType: .commandResult,
            threadID: thread.id.uuidString,
            status: .confirmed,
            commandResult: result
        )
        thread.messages.append(Message(role: .assistant, content: AssistantCardCodec.encode(payload), thread: thread))

        let history = ModelConfiguration.defaultModel.getPromptHistory(
            thread: thread,
            systemPrompt: "System"
        )

        let content = history.last?["content"] ?? ""
        XCTAssertTrue(content.contains("Slash command: /today"))
        XCTAssertTrue(content.contains("Review roadmap"))
    }

    func testPromptHistoryWithoutRecapDropsOldestTurnFirst() {
        V2FeatureFlags.llmChatContextStrategy = .bounded
        let thread = LifeBoard.Thread()
        thread.messages = [
            Message(role: .user, content: String(repeating: "OLD ", count: 2_500), thread: thread),
            Message(role: .assistant, content: String(repeating: "ASSISTANT ", count: 2_500), thread: thread),
            Message(role: .user, content: "LATEST TURN MUST SURVIVE", thread: thread)
        ]

        let history = ModelConfiguration.defaultModel.getPromptHistory(
            thread: thread,
            systemPrompt: "System"
        )

        let combined = history.compactMap { $0["content"] }.joined(separator: "\n")
        XCTAssertFalse(combined.contains("OLD OLD"))
        XCTAssertTrue(combined.contains("LATEST TURN MUST SURVIVE"))
    }

    func testPromptHistoryDoesNotInjectRecapEvenForFullStrategy() {
        V2FeatureFlags.llmChatContextStrategy = .full
        let thread = LifeBoard.Thread()
        for index in 0..<10 {
            thread.messages.append(
                Message(
                    role: index.isMultiple(of: 2) ? .user : .assistant,
                    content: "message \(index) " + String(repeating: "body ", count: 200),
                    thread: thread
                )
            )
        }

        let composedPrompt = LLMSystemPromptComposer.compose(
            basePrompt: String(repeating: "base ", count: 250),
            model: ModelConfiguration.defaultModel,
            personalMemory: "Personal memory marker survives",
            executiveContext: "Executive marker survives",
            slashContext: "Slash marker survives",
            taskContext: "Task marker survives"
        )

        let history = ModelConfiguration.defaultModel.getPromptHistory(
            thread: thread,
            systemPrompt: composedPrompt
        )

        XCTAssertEqual(history.first?["role"], "system")
        XCTAssertGreaterThan(history.count, 1)
        XCTAssertNotEqual(history.dropFirst().first?["role"], "system")
        XCTAssertTrue(history.first?["content"]?.contains("Personal memory marker survives") == true)
        XCTAssertTrue(history.first?["content"]?.contains("Executive marker survives") == true)
        XCTAssertTrue(history.first?["content"]?.contains("Slash marker survives") == true)
        XCTAssertTrue(history.first?["content"]?.contains("Task marker survives") == true)
        XCTAssertFalse(history.dropFirst().contains(where: { ($0["content"] ?? "").contains("Earlier context recap") }))
    }

    func testSystemPromptComposerPreservesTaskContextUnderOverflow() {
        let model = ModelConfiguration.defaultModel
        let prompt = LLMSystemPromptComposer.compose(
            basePrompt: String(repeating: "base ", count: 400),
            model: model,
            additionalInstruction: String(repeating: "instruction ", count: 400),
            personalMemory: String(repeating: "memory ", count: 400),
            executiveContext: "Executive marker survives",
            slashContext: "Slash marker survives",
            taskContext: "Task marker survives"
        )

        XCTAssertTrue(prompt.contains("Task marker survives"))
        XCTAssertTrue(prompt.contains("Slash marker survives"))
        XCTAssertTrue(prompt.contains("Executive marker survives"))
        XCTAssertLessThanOrEqual(
            LLMTokenBudgetEstimator.estimatedTokenCount(for: prompt),
            model.tokenBudget.inputTokens
        )
    }

    func testPromptMigrationUpdatesLegacyBuiltInPromptOnly() {
        let migrated = AppManager.migratedBuiltInSystemPrompt(
            "You are Eva, a clever personal assistant. Keep tasks and priorities aligned. Be brief, clear, and helpful. Use simple markdown, short lists, and casual dates. Use only provided context. Do not invent details."
        )

        XCTAssertEqual(migrated, AppManager.defaultSystemPrompt)
    }

    func testPromptMigrationUpdatesPreviousBuiltInDefaultPrompt() {
        let migrated = AppManager.migratedBuiltInSystemPrompt(AppManager.previousDefaultSystemPrompt)

        XCTAssertEqual(migrated, AppManager.defaultSystemPrompt)
    }

    func testPromptMigrationPreservesCustomPrompt() {
        XCTAssertNil(AppManager.migratedBuiltInSystemPrompt("Custom prompt"))
    }

}
