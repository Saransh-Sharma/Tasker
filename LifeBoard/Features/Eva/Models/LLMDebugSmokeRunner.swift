import Foundation
import MLX
import MLXLMCommon

#if DEBUG
@MainActor
enum LLMDebugSmokeRunner {
    private static let smokeSystemPrompt = "Answer in one short sentence. No intro. No markdown."
    private static let smokeUserPrompt = "What can you help me with today?"

    private(set) static var lastResults: [LLMRuntimeSmokeTestResult] = []
    private static var inFlightTask: Task<Void, Never>?

    static func scheduleIfEnabled() {
        guard V2FeatureFlags.llmRuntimeSmokeEnabled else { return }
        guard inFlightTask == nil else { return }

        inFlightTask = Task { @MainActor in
            defer { inFlightTask = nil }
            await runInstalledModelsSmoke()
        }
    }

    static func installedModels(defaults: UserDefaults, requested: String?) -> [ModelConfiguration] {
        // Reading the catalog must not persist a new selection or prune caches.
        let names = LLMPersistedModelSelection.loadInstalledModels(defaults: defaults)
        let state = LLMPersistedModelSelection.normalizedState(installedModels: names, currentModelName: nil)
        return state.installedModels
            .filter { requested == nil || $0 == requested }
            .compactMap(ModelConfiguration.getModelByName)
    }

    static func runInstalledModelsSmoke(defaults: UserDefaults = .standard) async {
        let requested = ProcessInfo.processInfo.environment["LIFEBOARD_SMOKE_MODEL"]
        let models = installedModels(defaults: defaults, requested: requested)
        let paired = requested != nil && ProcessInfo.processInfo.environment["LIFEBOARD_SMOKE_WARM_REPEAT"] == "1"
        guard models.isEmpty == false else {
            logWarning(
                event: "llm_runtime_smoke_skipped",
                message: "Skipped runtime smoke because no installed supported models were found",
                fields: [:]
            )
            lastResults = []
            return
        }

        // Never unload the active conversation or switch the person's model.
        let evaluator = LLMEvaluator()
        var results: [LLMRuntimeSmokeTestResult] = []

        for model in models {
            for pass in 0..<(paired ? 2 : 1) {
                let result = await LLMRuntimeSmokeTester.run(model: model) { _ in
                    try await probe(model: model, evaluator: evaluator, warm: pass == 1)
                }
                results.append(result)
                logWarning(
                    event: "llm_runtime_smoke_result",
                    message: "Completed debug runtime smoke check for installed model",
                    fields: smokeLogFields(for: result)
                )
                guard result.status == .supported, result.fallbackShown == false else { break }
            }
            await evaluator.unloadNow()
        }

        lastResults = results
        logWarning(
            event: "llm_runtime_smoke_summary",
            message: "Completed debug runtime smoke pass across installed models",
            fields: [
                "model_count": String(models.count),
                "sample_count": String(results.count),
                "failed_count": String(results.filter { $0.status == .failed }.count),
                "fallback_count": String(results.filter { $0.fallbackShown == true }.count)
            ]
        )
    }

    /// Elapsed time to the evaluator's first token callback and total
    /// generation throughput including prefill. Excludes model preparation.
    @MainActor
    final class Sample {
        let start: TimeInterval
        private(set) var firstTokenMs: Int?

        init(start: TimeInterval = ProcessInfo.processInfo.systemUptime) {
            self.start = start
        }

        func firstToken(at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
            guard firstTokenMs == nil, time >= start else { return }
            firstTokenMs = Int(((time - start) * 1_000).rounded())
        }

        func throughput(tokens: Int, end: TimeInterval) -> Double? {
            guard let firstTokenMs, tokens > 0, end > start,
                  ((end - start) * 1_000).rounded() >= Double(firstTokenMs) else { return nil }
            return Double(tokens) / (end - start)
        }
    }

    private static func probe(
        model: ModelConfiguration,
        evaluator: LLMEvaluator,
        warm: Bool
    ) async throws -> LLMRuntimeSmokeMetrics {
        let runtime = EvaTurnRuntime.offline(model: model, route: .debugSmoke)
        guard (evaluator.loadedModelName == model.name) == warm else {
            throw NSError(domain: "LLMDebugSmokeRunner", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Unexpected local model state"])
        }
        let preparationStart = ProcessInfo.processInfo.systemUptime
        if !warm { _ = try await evaluator.prepare(modelName: model.name) }
        let preparationMs = (ProcessInfo.processInfo.systemUptime - preparationStart) * 1_000
        let thread = Thread()
        thread.messages = [
            Message(role: .user, content: smokeUserPrompt, thread: thread)
        ]
        let requestOptions = LLMGenerationRequestOptions.interactiveChat(for: model)

        let sample = Sample()
        let visibleOutput = await evaluator.generate(
            modelName: model.name,
            thread: thread,
            systemPrompt: smokeSystemPrompt,
            profile: .debugSmoke,
            requestOptions: requestOptions,
            turnRuntime: runtime,
            onFirstToken: { sample.firstToken() }
        )
        let end = ProcessInfo.processInfo.systemUptime
        let rawOutput = evaluator.lastRawOutput.isEmpty ? visibleOutput : evaluator.lastRawOutput

        let assessment = LLMChatOutputClassifier.assess(
            rawOutput: rawOutput,
            modelName: model.name,
            userPrompt: smokeUserPrompt,
            terminationReason: evaluator.lastTerminationReason
        )
        let rawTrimmed = rawOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackShown = !(assessment.templateMismatch && assessment.salvageOutput.isEmpty == false) &&
            (!assessment.qualityAssessment.isAcceptable || assessment.finalOutput.isEmpty)

        guard !evaluator.lastGenerationTimedOut, !evaluator.cancelled,
              evaluator.loadedModelName == model.name, let latency = sample.firstTokenMs,
              let rate = sample.throughput(tokens: evaluator.lastGeneratedTokenCount, end: end) else {
            throw NSError(domain: "LLMDebugSmokeRunner", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Incomplete local generation"])
        }
        if !fallbackShown {
            logWarning(
                event: "llm_runtime_smoke_timing",
                message: "Synthetic offline generation including prefill",
                fields: [
                    "model_name": model.name,
                    "warm_repeat": String(warm),
                    "model_prepare_ms": String(preparationMs),
                    "first_token_ms": String(latency),
                    "generation_tokens": String(evaluator.lastGeneratedTokenCount),
                    "end_to_end_tokens_per_second": String(rate)
                ]
            )
        }
        return LLMRuntimeSmokeMetrics(
            firstTokenLatencyMs: latency,
            peakMemoryMB: Int(MLX.Memory.activeMemory / 1024 / 1024),
            terminationReason: evaluator.lastTerminationReason,
            rawOutputPreview: LoggingService.previewText(rawTrimmed, maxLength: 128),
            sanitizedOutputPreview: LoggingService.previewText(
                assessment.templateMismatch ? assessment.salvageOutput : assessment.finalOutput,
                maxLength: 128
            ),
            sanitizationEmptiedNonEmptyRaw: rawTrimmed.isEmpty == false && assessment.finalOutput.isEmpty,
            fallbackShown: fallbackShown
        )
    }

    private static func smokeLogFields(for result: LLMRuntimeSmokeTestResult) -> [String: String] {
        var fields: [String: String] = [
            "model_name": result.modelName,
            "status": result.status == .supported ? "supported" : "failed",
            "probe_duration_ms": result.prepareDurationMs.map(String.init) ?? "nil",
            "termination_reason": result.terminationReason ?? "nil",
            "fallback_shown": result.fallbackShown == true ? "true" : "false"
        ]
        if let rawOutputPreview = result.rawOutputPreview {
            fields["raw_output_preview"] = rawOutputPreview.replacingOccurrences(of: "\n", with: "\\n")
        }
        if let sanitizedOutputPreview = result.sanitizedOutputPreview {
            fields["sanitized_output_preview"] = sanitizedOutputPreview.replacingOccurrences(of: "\n", with: "\\n")
        }
        if let errorDescription = result.errorDescription {
            fields["error"] = errorDescription
        }
        return fields
    }
}
#endif
