import Foundation
import MLXLMCommon

struct TaskBreakdownOutput {
    let steps: [String]
    let modelName: String?
    let routeBanner: String?
}

struct TaskBreakdownRouteDecision: Sendable {
    let modelName: String?
    let bannerMessage: String?

    static let heuristicOnly = TaskBreakdownRouteDecision(modelName: nil, bannerMessage: nil)

    @MainActor
    static func current() -> TaskBreakdownRouteDecision {
        let route = AIChatModeRouter.route(for: .breakdown)
        return TaskBreakdownRouteDecision(
            modelName: EvaModelSelection.resolve(route.selectedModelName),
            bannerMessage: route.bannerMessage
        )
    }
}

@MainActor
final class TaskBreakdownService {
    @MainActor static let shared = TaskBreakdownService()

    private let llm: LLMEvaluator
    private let resolveRoute: @MainActor () -> TaskBreakdownRouteDecision

    var lastGenerationTimedOut: Bool {
        llm.lastGenerationTimedOut
    }

    /// Initializes a new instance.
    init(
        llm: LLMEvaluator? = nil,
        resolveRoute: @escaping @MainActor () -> TaskBreakdownRouteDecision = TaskBreakdownRouteDecision.current
    ) {
        self.llm = llm ?? LLMRuntimeCoordinator.shared.evaluator
        self.resolveRoute = resolveRoute
    }

    /// Title-only starting point for the checklist. This path requires no
    /// model, network, chat history, project details or Journal access.
    static func firstStep(for title: String) -> String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = name.split(separator: " ", maxSplits: 1)
        guard parts.count == 2 else { return String(localized: "List what you need for \(name)") }
        let subject = String(parts[1])
        switch parts[0].lowercased() {
        case "archive", "file": return String(localized: "Find the latest version of \(subject)")
        case "write", "draft": return String(localized: "Outline three points for \(subject)")
        case "call", "phone": return String(localized: "Find the number for \(subject)")
        case "email", "message": return String(localized: "Draft an opening line for \(subject)")
        case "review", "read": return String(localized: "Open \(subject) and flag the first question")
        case "pay": return String(localized: "Check the amount due for \(subject)")
        case "book", "schedule": return String(localized: "Find two times for \(subject)")
        case "buy", "order": return String(localized: "Compare two prices for \(subject)")
        default: return String(localized: "List what you need for \(subject)")
        }
    }

    /// Use an installed model only on explicit request. Capture the resolved
    /// local route so a preference change cannot send this title to the cloud.
    func localStep(for title: String) async -> String? {
        let route = resolveRoute()
        guard !llm.running, let name = route.modelName, !EvaModelSelection.isCloud(name),
              let model = ModelConfiguration.getModelByName(name) else { return nil }
        let local = TaskBreakdownService(llm: llm, resolveRoute: { route })
        let result = await local.refine(taskTitle: title, taskDetails: nil, projectName: nil,
                                        turnRuntime: .offline(model: model, route: LLMGenerationProfile.breakdown.cloudRoute))
        guard !Task.isCancelled, resolveRoute().modelName == name else { return nil }
        return result.steps.first
    }

    /// Executes generateSteps.
    func generateSteps(
        taskTitle: String,
        taskDetails: String?,
        projectName: String?
    ) async -> [String] {
        await generate(taskTitle: taskTitle, taskDetails: taskDetails, projectName: projectName).steps
    }

    /// Executes immediateHeuristicSteps.
    func immediateHeuristicSteps(
        taskTitle: String,
        taskDetails: String?,
        projectName: String?
    ) -> TaskBreakdownOutput {
        let route = resolveRoute()
        let fallback = heuristicBreakdown(
            taskTitle: taskTitle,
            taskDetails: taskDetails,
            projectName: projectName
        )
        return TaskBreakdownOutput(
            steps: enforceStepContract(candidate: fallback, fallback: fallback),
            modelName: nil,
            routeBanner: route.bannerMessage
        )
    }

    /// Executes generate.
    func generate(
        taskTitle: String,
        taskDetails: String?,
        projectName: String?
    ) async -> TaskBreakdownOutput {
        await refine(
            taskTitle: taskTitle,
            taskDetails: taskDetails,
            projectName: projectName
        )
    }

    /// Executes refine.
    func refine(
        taskTitle: String,
        taskDetails: String?,
        projectName: String?,
        turnRuntime: EvaTurnRuntime? = nil
    ) async -> TaskBreakdownOutput {
        let trimmedTitle = taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedTitle.isEmpty == false else {
            return TaskBreakdownOutput(steps: [], modelName: nil, routeBanner: nil)
        }

        let route = resolveRoute()
        let fallbackSteps = heuristicBreakdown(
            taskTitle: trimmedTitle,
            taskDetails: taskDetails,
            projectName: projectName
        )

        guard let modelName = route.modelName else {
            return TaskBreakdownOutput(
                steps: enforceStepContract(candidate: fallbackSteps, fallback: fallbackSteps),
                modelName: nil,
                routeBanner: route.bannerMessage
            )
        }

        let thread = Thread()
        thread.messages.append(
            Message(
                role: .user,
                content: breakdownUserPrompt(
                    taskTitle: trimmedTitle,
                    taskDetails: taskDetails,
                    projectName: projectName
                ),
                thread: thread
            )
        )
        let output = await llm.generate(
            modelName: modelName,
            thread: thread,
            systemPrompt: breakdownSystemPrompt,
            profile: .breakdown,
            requestOptions: .structuredOutput(for: ModelConfiguration.getModelByName(modelName) ?? .defaultModel),
            turnRuntime: turnRuntime
        )

        let parsed = decodeSteps(from: output) ?? []
        return TaskBreakdownOutput(
            steps: enforceStepContract(candidate: parsed, fallback: fallbackSteps),
            modelName: modelName,
            routeBanner: route.bannerMessage
        )
    }

    private var breakdownSystemPrompt: String {
        """
        You break one task into actionable subtasks.
        Return ONLY a JSON array of strings, no markdown and no prose.
        Rules:
        - return 3 to 6 steps
        - each step should be actionable and under 2 hours
        - keep each step under 80 characters
        """
    }

    /// Executes breakdownUserPrompt.
    private func breakdownUserPrompt(
        taskTitle: String,
        taskDetails: String?,
        projectName: String?
    ) -> String {
        """
        task_title: "\(taskTitle)"
        task_details: "\(taskDetails?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")"
        project_name: "\(projectName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")"
        """
    }

    /// Executes decodeSteps.
    private func decodeSteps(from raw: String) -> [String]? {
        let candidates = [
            raw.trimmingCharacters(in: .whitespacesAndNewlines),
            repairJSON(raw)
        ]
        for candidate in candidates {
            guard let data = candidate.data(using: .utf8) else { continue }
            guard let parsed = try? JSONDecoder().decode([String].self, from: data) else { continue }
            let normalized = normalizeSteps(parsed)
            if normalized.isEmpty == false {
                return normalized
            }
        }
        return nil
    }

    /// Executes repairJSON.
    private func repairJSON(_ raw: String) -> String {
        let stripped = raw
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = stripped.firstIndex(of: "["),
           let last = stripped.lastIndex(of: "]"),
           first <= last {
            return String(stripped[first...last])
        }
        return stripped
    }

    /// Executes normalizeSteps.
    private func normalizeSteps(_ input: [String]) -> [String] {
        var seen = Set<String>()
        var output: [String] = []
        for raw in input {
            let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard normalized.isEmpty == false else { continue }
            let dedupeKey = normalized.lowercased()
            guard seen.insert(dedupeKey).inserted else { continue }
            output.append(normalized)
            if output.count == 6 {
                break
            }
        }
        return output
    }

    /// Executes enforceStepContract.
    private func enforceStepContract(candidate: [String], fallback: [String]) -> [String] {
        var merged = normalizeSteps(candidate)
        let fallbackNormalized = normalizeSteps(fallback)

        if merged.count < 3 {
            for step in fallbackNormalized where merged.count < 3 {
                if merged.contains(where: { $0.caseInsensitiveCompare(step) == .orderedSame }) == false {
                    merged.append(step)
                }
            }
        }

        if merged.count < 3 {
            let defaults = [
                String(localized: "Define what done looks like"),
                String(localized: "Gather what you need"),
                String(localized: "Draft a first pass")
            ]
            for step in defaults where merged.count < 3 {
                if merged.contains(where: { $0.caseInsensitiveCompare(step) == .orderedSame }) == false {
                    merged.append(step)
                }
            }
        }

        if merged.count > 6 {
            merged = Array(merged.prefix(6))
        }

        return merged
    }

    /// Executes heuristicBreakdown.
    private func heuristicBreakdown(
        taskTitle: String,
        taskDetails: String?,
        projectName: String?
    ) -> [String] {
        var steps: [String] = []
        if let details = taskDetails?.trimmingCharacters(in: .whitespacesAndNewlines), details.isEmpty == false {
            let sentences = details
                .split(separator: ".")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.isEmpty == false }
            steps.append(contentsOf: sentences.prefix(3).map { "Handle: \($0)" })
        }

        if steps.isEmpty {
            let prefix = projectName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let project = (prefix?.isEmpty == false) ? " for \(prefix!)" : ""
            steps = [
                String(localized: "Define what done looks like") + project,
                String(localized: "Gather what you need"),
                String(localized: "Draft a first pass"),
                String(localized: "Review and finish")
            ]
        }

        return Array(normalizeSteps(steps).prefix(6))
    }
}
