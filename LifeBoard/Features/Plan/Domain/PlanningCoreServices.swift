import Foundation

public struct DefaultPlanningScenarioCoordinator: PlanningScenarioCoordinating {
    private let planning: any PlanningRepository & InternalTimeBlockRepository
    private let mutations: any PlanningMutationRepository

    public init(
        planning: any PlanningRepository & InternalTimeBlockRepository,
        mutations: any PlanningMutationRepository
    ) {
        self.planning = planning
        self.mutations = mutations
    }

    public func apply(_ scenario: PlanningScenario) async throws -> PlanMutationReceipt {
        let taskIDs = Set(
            scenario.touchedRecords
                .filter { $0.kind == "task" }
                .map(\.recordID)
        )
        let taskVersions = Dictionary(
            uniqueKeysWithValues: try await planning.fetchTaskMetadata(taskIDs: taskIDs)
                .map { ($0.taskID, $0.updatedAt) }
        )
        let blockVersions = Dictionary(
            uniqueKeysWithValues: try await planning
                .fetchTimeBlocks(from: .distantPast, to: .distantFuture)
                .map { ($0.id, $0.updatedAt) }
        )
        let changed = scenario.touchedRecords.compactMap { touched -> UUID? in
            let current = touched.kind == "timeBlock"
                ? blockVersions[touched.recordID]
                : taskVersions[touched.recordID]
            return current == touched.version ? nil : touched.recordID
        }
        guard changed.isEmpty else {
            throw PlanningScenarioApplyError.versionConflict(
                changedRecordIDs: changed.sorted { $0.uuidString < $1.uuidString }
            )
        }

        let receipt = try await mutations.prepare(
            .batch(scenario.proposedMutations),
            source: scenario.receiptSource
                ?? "planning.scenario.\(scenario.source.rawValue)",
            summary: scenario.diff.map(\.title).joined(separator: ", ")
        )
        try await mutations.apply(receiptID: receipt.id)
        return receipt
    }
}

public enum MinimumViableDayScenarioBuilder {
    /// A deliberately small day: essential care, one achievable outcome, and a
    /// protected rest block. It never relabels the entire backlog as "low
    /// priority".
    public static func make(
        from snapshot: PlanDaySnapshot,
        selection: MinimumViableDaySelection = .init(),
        now: Date = Date()
    ) -> PlanningScenario {
        let available = snapshot.unscheduledTasks.filter(\.dependenciesReady)
        let careWords = ["care", "medication", "medicine", "water", "meal", "eat", "rest"]
        let inferredCare = available.first { task in
            careWords.contains { task.title.lowercased().contains($0) }
        }
        let care = selection.careTaskID
            .flatMap { id in available.first { $0.id == id } }
            ?? inferredCare
        let inferredOutcome = available
            .filter { $0.id != care?.id && ($0.estimatedDuration ?? .infinity) <= 30 * 60 }
            .sorted {
                if $0.priority != $1.priority { return priorityRank($0.priority) > priorityRank($1.priority) }
                return $0.id.uuidString < $1.id.uuidString
            }
            .first
        let outcome = selection.outcomeTaskID
            .flatMap { id in
                available.first { $0.id == id && $0.id != care?.id }
            }
            ?? inferredOutcome
        let selected = [care, outcome].compactMap { $0 }

        let taskMutations = selected.map { task -> PlanMutation in
            var after = task.metadata
            after.planningDay = snapshot.day
            after.commitmentLevel = .mustDo
            after.updatedAt = now
            return .saveTaskMetadata(before: task.metadata, after: after)
        }
        let chosenRestWindow = selection.restWindowID
            .flatMap { id in snapshot.freeWindows.first { $0.id == id } }
        let restWindow = chosenRestWindow?.upcoming(now: now, minimum: 15 * 60)
            ?? snapshot.freeWindows
                .upcoming(now: now, minimum: 15 * 60)
                .min { $0.startAt < $1.startAt }
        let restMutation: PlanMutation? = restWindow.map { window in
                .saveTimeBlock(
                    before: nil,
                    after: InternalTimeBlock(
                        title: String(localized: "Rest"),
                        startAt: window.startAt,
                        endAt: window.startAt.addingTimeInterval(min(30 * 60, window.duration)),
                        planningContext: .personal,
                        createdAt: now,
                        updatedAt: now
                    )
                )
            }

        var preview = snapshot
        preview.plannedTasks.append(contentsOf: selected.map { task in
            var copy = task
            copy.metadata.planningDay = snapshot.day
            copy.metadata.commitmentLevel = .mustDo
            return copy
        })
        let selectedIDs = Set(selected.map(\.id))
        preview.unscheduledTasks.removeAll { selectedIDs.contains($0.id) }
        if case let .saveTimeBlock(_, rest)? = restMutation {
            preview.blocks.append(rest)
        }

        return PlanningScenario(
            source: .minimumViableDay,
            touchedRecords: selected.map {
                PlanningTouchedRecord(kind: "task", recordID: $0.id, version: $0.metadata.updatedAt)
            },
            proposedMutations: taskMutations + [restMutation].compactMap { $0 },
            diff: [
                PlanningScenarioDiff(
                    title: String(localized: "Care"),
                    after: care?.title ?? String(localized: "None found")
                ),
                PlanningScenarioDiff(
                    title: String(localized: "Outcome"),
                    after: outcome?.title ?? String(localized: "None found")
                ),
                PlanningScenarioDiff(
                    title: String(localized: "Rest"),
                    after: restMutation == nil ? String(localized: "No free time") : String(localized: "Up to 30 min")
                )
            ],
            preview: preview,
            validationIssues: [
                care == nil ? String(localized: "Pick a care task.") : nil,
                outcome == nil ? String(localized: "Pick an outcome.") : nil,
                restMutation == nil ? String(localized: "Pick a rest time.") : nil
            ].compactMap { $0 },
            createdAt: now
        )
    }

    private static func priorityRank(_ priority: FocusPriorityBand) -> Int {
        switch priority {
        case .low: 0
        case .medium: 1
        case .high: 2
        case .urgent: 3
        }
    }
}

public struct DefaultPlanningDayResolver: PlanningDayResolver {
    public init() {}

    public func resolve(
        _ day: PlanningDay,
        in destinationTimeZone: TimeZone,
        policy: PlanningDayTravelPolicy,
        calendar: Calendar = .current
    ) -> PlanningDay {
        switch policy {
        case .preserveIntendedDay:
            return PlanningDay(
                year: day.year,
                month: day.month,
                day: day.day,
                timeZoneIdentifier: day.timeZoneIdentifier
            )
        case .followAbsoluteDate:
            guard let absoluteStart = day.startDate(calendar: calendar) else { return day }
            return PlanningDay(date: absoluteStart, timeZone: destinationTimeZone, calendar: calendar)
        }
    }
}

public enum FitsNextService {
    /// Produces every task-to-gap pairing that can actually fit.
    ///
    /// A task can appear more than once when several real openings work. The
    /// candidate owns its chosen gap, so tapping it never silently substitutes
    /// the first future window.
    public static func candidates(
        tasks: [PlanningTaskSummary],
        windows: [FreeWindow],
        now: Date = Date()
    ) -> [TaskFreeWindowCandidate] {
        let eligibleWindows = windows
            .filter { $0.endAt > now && $0.duration >= 15 * 60 }
            .sorted {
                if $0.startAt != $1.startAt { return $0.startAt < $1.startAt }
                return $0.endAt < $1.endAt
            }
        let eligibleTasks = tasks
            .filter {
                $0.dependenciesReady
                    && ($0.estimatedDuration ?? 0) >= 15 * 60
            }
            .sorted {
                if $0.priority != $1.priority {
                    return priorityRank($0.priority) > priorityRank($1.priority)
                }
                return $0.id.uuidString < $1.id.uuidString
            }

        return eligibleWindows.flatMap { window in
            eligibleTasks.compactMap { task in
                guard
                    let estimate = task.estimatedDuration,
                    estimate <= window.duration
                else { return nil }
                return TaskFreeWindowCandidate(
                    taskID: task.id,
                    taskTitle: task.title,
                    estimate: estimate,
                    window: window
                )
            }
        }
    }

    private static func priorityRank(_ priority: FocusPriorityBand) -> Int {
        switch priority {
        case .low: 0
        case .medium: 1
        case .high: 2
        case .urgent: 3
        }
    }
}

public enum FreeWindowService {
    public static func calculate(
        workingIntervals: [DateInterval],
        occupiedIntervals: [DateInterval],
        minimumDuration: TimeInterval = 15 * 60
    ) -> [FreeWindow] {
        let minimumDuration = max(0, minimumDuration)
        let mergedOccupied = merge(occupiedIntervals)
        return merge(workingIntervals).flatMap { work -> [FreeWindow] in
            var cursor = work.start
            var windows: [FreeWindow] = []
            for occupied in mergedOccupied where occupied.end > work.start && occupied.start < work.end {
                let busyStart = max(work.start, occupied.start)
                let busyEnd = min(work.end, occupied.end)
                if busyStart.timeIntervalSince(cursor) >= minimumDuration {
                    windows.append(FreeWindow(startAt: cursor, endAt: busyStart))
                }
                cursor = max(cursor, busyEnd)
                if cursor >= work.end { break }
            }
            if work.end.timeIntervalSince(cursor) >= minimumDuration {
                windows.append(FreeWindow(startAt: cursor, endAt: work.end))
            }
            return windows
        }
    }

    private static func merge(_ intervals: [DateInterval]) -> [DateInterval] {
        let sorted = intervals.filter { $0.duration > 0 }.sorted { $0.start < $1.start }
        guard var current = sorted.first else { return [] }
        var result: [DateInterval] = []
        for interval in sorted.dropFirst() {
            if interval.start <= current.end {
                current = DateInterval(start: current.start, end: max(current.end, interval.end))
            } else {
                result.append(current)
                current = interval
            }
        }
        result.append(current)
        return result
    }
}

public enum CapacityBudgetService {
    public static func calculate(
        workingIntervals: [DateInterval],
        fixedCalendarCommitments: [DateInterval],
        internalFixedBlocks: [DateInterval],
        userBuffer: TimeInterval,
        plannedEstimates: [TimeInterval?]
    ) -> CapacityBudget {
        let working = unionDuration(workingIntervals)
        let fixedCalendar = clippedUnionDuration(fixedCalendarCommitments, within: workingIntervals)
        let allBusy = clippedUnionDuration(fixedCalendarCommitments + internalFixedBlocks, within: workingIntervals)
        // Calendar context and LifeBoard blocks can overlap. Capacity pays for that
        // occupied time once while retaining an explainable category breakdown.
        let internalFixed = max(0, allBusy - fixedCalendar)
        return CapacityBudget(
            workingDuration: working,
            fixedCalendarDuration: fixedCalendar,
            internalFixedDuration: internalFixed,
            bufferDuration: userBuffer,
            plannedEstimatedDuration: plannedEstimates.compactMap { $0 }.reduce(0, +),
            missingEstimateCount: plannedEstimates.filter { $0 == nil }.count
        )
    }

    private static func clippedUnionDuration(_ intervals: [DateInterval], within working: [DateInterval]) -> TimeInterval {
        let clipped = intervals.flatMap { interval in
            working.compactMap { work -> DateInterval? in
                let start = max(interval.start, work.start)
                let end = min(interval.end, work.end)
                return end > start ? DateInterval(start: start, end: end) : nil
            }
        }
        return unionDuration(clipped)
    }

    private static func unionDuration(_ intervals: [DateInterval]) -> TimeInterval {
        let sorted = intervals
            .filter { $0.duration > 0 }
            .sorted { $0.start < $1.start }
        guard var current = sorted.first else { return 0 }
        var duration: TimeInterval = 0
        for interval in sorted.dropFirst() {
            if interval.start <= current.end {
                current = DateInterval(start: current.start, end: max(current.end, interval.end))
            } else {
                duration += current.duration
                current = interval
            }
        }
        return duration + current.duration
    }
}

public struct DeterministicFocusRankingService: FocusRankingService {
    public init() {}

    public func rank(_ candidates: [FocusRankCandidate], context: FocusRankContext) -> [FocusRankResult] {
        let scored = candidates.map { candidate in
            (candidate: candidate, result: result(for: candidate, context: context))
        }
        return scored.sorted { lhs, rhs in
            compare(lhs, rhs, context: context)
        }.map(\.result)
    }

    private func result(for candidate: FocusRankCandidate, context: FocusRankContext) -> FocusRankResult {
        var exclusions: [FocusEligibilityExclusion] = []
        if candidate.isCompleted { exclusions.append(.completed) }
        if candidate.availability == .waiting { exclusions.append(.waiting) }
        if candidate.availability == .paused { exclusions.append(.paused) }
        if candidate.dependenciesReady == false { exclusions.append(.dependencyBlocked) }

        var missing: [String] = []
        let urgency = urgencyScore(dueDate: candidate.dueDate, now: context.now)
        let priority = candidate.commitmentLevel == .mustDo ? 20 : priorityScore(candidate.priority)

        let freeWindowFit: Int
        let durationFit: Int
        switch (candidate.estimatedDuration, context.freeWindowDuration) {
        case let (estimate?, window?):
            let ratio = window > 0 ? estimate / window : .infinity
            freeWindowFit = ratio <= 1 ? 15 : ratio <= 1.25 ? 8 : 0
            durationFit = ratio <= 0.75 ? 10 : ratio <= 1 ? 8 : ratio <= 1.25 ? 3 : 0
        case (nil, _):
            freeWindowFit = 8
            durationFit = 5
            missing.append("task estimate")
        case (_, nil):
            freeWindowFit = 8
            durationFit = 5
            missing.append("current free-window duration")
        }

        let energyFit: Int
        switch (candidate.requiredEnergy, context.availableEnergy) {
        case let (required?, available?): energyFit = available >= required ? 10 : max(0, 10 - (required - available) * 5)
        default:
            energyFit = 5
            missing.append("energy signal")
        }

        let contextFit: Int
        switch (candidate.planningContext, context.planningContext) {
        case (.neutral?, _), (_, .neutral?): contextFit = 5
        case let (taskContext?, activeContext?): contextFit = taskContext == activeContext ? 10 : 0
        default:
            contextFit = 5
            missing.append("work or personal context")
        }

        let dependency = candidate.dependenciesReady ? 5 : 0
        let weekly = candidate.alignsWithWeeklyOutcome ? 5 : 0
        let components: [FocusRankComponent: Int] = [
            .urgency: urgency,
            .priority: priority,
            .freeWindowFit: freeWindowFit,
            .durationFit: durationFit,
            .energyFit: energyFit,
            .contextFit: contextFit,
            .dependencyReadiness: dependency,
            .weeklyOutcomeAlignment: weekly
        ]

        let reasons = humanReasons(
            candidate: candidate,
            components: components,
            estimateMissing: candidate.estimatedDuration == nil
        )
        return FocusRankResult(
            candidateID: candidate.id,
            totalScore: components.values.reduce(0, +),
            componentScores: components,
            eligibilityExclusions: exclusions,
            confidence: max(0.25, 1 - Double(Set(missing).count) * 0.15),
            reasons: reasons,
            missingInformation: Array(Set(missing)).sorted()
        )
    }

    private func compare(
        _ lhs: (candidate: FocusRankCandidate, result: FocusRankResult),
        _ rhs: (candidate: FocusRankCandidate, result: FocusRankResult),
        context: FocusRankContext
    ) -> Bool {
        if lhs.result.isEligible != rhs.result.isEligible { return lhs.result.isEligible }
        if lhs.candidate.isActiveSession != rhs.candidate.isActiveSession { return lhs.candidate.isActiveSession }
        let lhsPinned = lhs.candidate.pinOrder != nil
        let rhsPinned = rhs.candidate.pinOrder != nil
        if lhsPinned != rhsPinned { return lhsPinned }
        if lhs.candidate.pinOrder != rhs.candidate.pinOrder {
            return (lhs.candidate.pinOrder ?? .max) < (rhs.candidate.pinOrder ?? .max)
        }
        if lhs.candidate.commitmentLevel != rhs.candidate.commitmentLevel {
            return lhs.candidate.commitmentLevel == .mustDo
        }
        if lhs.result.totalScore != rhs.result.totalScore { return lhs.result.totalScore > rhs.result.totalScore }
        if lhs.candidate.planningDay != rhs.candidate.planningDay {
            return optionalDay(lhs.candidate.planningDay, precedes: rhs.candidate.planningDay)
        }
        if lhs.candidate.dueDate != rhs.candidate.dueDate {
            return (lhs.candidate.dueDate ?? .distantFuture) < (rhs.candidate.dueDate ?? .distantFuture)
        }
        return lhs.candidate.id.uuidString < rhs.candidate.id.uuidString
    }

    private func optionalDay(_ lhs: PlanningDay?, precedes rhs: PlanningDay?) -> Bool {
        switch (lhs, rhs) {
        case let (lhs?, rhs?): lhs < rhs
        case (_?, nil): true
        default: false
        }
    }

    private func urgencyScore(dueDate: Date?, now: Date) -> Int {
        guard let dueDate else { return 0 }
        let days = dueDate.timeIntervalSince(now) / 86_400
        if days < 0 { return 25 }
        if days <= 1 { return 23 }
        if days <= 3 { return 20 }
        if days <= 7 { return 15 }
        if days <= 14 { return 10 }
        return 5
    }

    private func priorityScore(_ priority: FocusPriorityBand) -> Int {
        switch priority {
        case .low: 5
        case .medium: 10
        case .high: 15
        case .urgent: 20
        }
    }

    private func humanReasons(
        candidate: FocusRankCandidate,
        components: [FocusRankComponent: Int],
        estimateMissing: Bool
    ) -> [FocusRankReason] {
        var reasons: [FocusRankReason] = []
        if candidate.commitmentLevel == .mustDo {
            reasons.append(.init(component: .priority, text: String(localized: "Marked must do.")))
        }
        if (components[.urgency] ?? 0) >= 20 {
            reasons.append(.init(component: .urgency, text: String(localized: "Due soon.")))
        }
        if (components[.freeWindowFit] ?? 0) >= 15 {
            reasons.append(.init(component: .freeWindowFit, text: String(localized: "Fits your free time.")))
        }
        if (components[.energyFit] ?? 0) >= 10 {
            reasons.append(.init(component: .energyFit, text: String(localized: "Matches your energy.")))
        }
        if candidate.alignsWithWeeklyOutcome {
            reasons.append(.init(component: .weeklyOutcomeAlignment, text: String(localized: "Part of a weekly goal.")))
        }
        if estimateMissing {
            reasons.append(.init(component: .durationFit, text: String(localized: "No estimate yet.")))
        }
        if reasons.count < 2 {
            reasons.append(.init(component: .dependencyReadiness, text: String(localized: "Ready to start.")))
        }
        return Array(reasons.prefix(3))
    }
}

public enum PlanningDependencyService {
    public static func cycle(taskIDs: Set<UUID>, dependencies: [UUID: Set<UUID>]) -> [UUID]? {
        enum Mark { case visiting, visited }
        var marks: [UUID: Mark] = [:]
        var stack: [UUID] = []

        func visit(_ id: UUID) -> [UUID]? {
            if marks[id] == .visiting {
                guard let index = stack.firstIndex(of: id) else { return [id] }
                return Array(stack[index...]) + [id]
            }
            if marks[id] == .visited { return nil }
            marks[id] = .visiting
            stack.append(id)
            for dependency in (dependencies[id] ?? []).sorted(by: { $0.uuidString < $1.uuidString })
            where taskIDs.contains(dependency) {
                if let cycle = visit(dependency) { return cycle }
            }
            _ = stack.popLast()
            marks[id] = .visited
            return nil
        }

        for id in taskIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            if let cycle = visit(id) { return cycle }
        }
        return nil
    }

    public static func dependencyReady(
        taskID: UUID,
        dependencies: [UUID: Set<UUID>],
        completedTaskIDs: Set<UUID>
    ) -> Bool {
        (dependencies[taskID] ?? []).isSubset(of: completedTaskIDs)
    }
}

public struct DeterministicPlanRepairService: PlanRepairService {
    public init() {}

    public func proposals(for snapshot: PlanDaySnapshot, now: Date) -> [PlanRepairProposal] {
        var proposals: [PlanRepairProposal] = []
        // The drift rule itself lives in `PlanDriftResolver` rather than here,
        // so Home's loop spine and this deck cannot disagree about what has
        // slipped. Note the resolver covers *only* the `.missedPlannedWork`
        // branch: `.overloadedWindow` below is a statement about the shape of
        // the day, not about time having passed, and is deliberately not drift.
        for drifted in PlanDriftResolver.driftedBlocks(in: snapshot, now: now) {
            let block = drifted.block
            proposals.append(.init(
                id: stableID(seed: "missed:\(block.id.uuidString):\(snapshot.day.year)-\(snapshot.day.month)-\(snapshot.day.day)"),
                trigger: .missedPlannedWork,
                taskID: drifted.taskID,
                timeBlockID: block.id,
                actions: [.resume, .moveLaterToday, .moveToAnotherDay, .split, .`defer`, .leaveUnchanged, .askEva],
                explanation: String(localized: "This time block has passed."),
                createdAt: now
            ))
        }
        if snapshot.capacity.overloadDuration > 0 {
            proposals.append(.init(
                id: stableID(seed: "overload:\(snapshot.day.year)-\(snapshot.day.month)-\(snapshot.day.day)"),
                trigger: .overloadedWindow,
                taskID: nil,
                timeBlockID: nil,
                actions: [.moveToAnotherDay, .split, .`defer`, .leaveUnchanged, .askEva],
                explanation: String(localized: "More planned than time."),
                createdAt: now
            ))
        }
        return proposals.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    private func stableID(seed: String) -> UUID {
        var bytes = Array(seed.utf8)
        while bytes.count < 16 { bytes.append(UInt8(bytes.count)) }
        var output = [UInt8](repeating: 0, count: 16)
        for (index, byte) in bytes.enumerated() { output[index % 16] &+= byte &+ UInt8(index % 251) }
        output[6] = (output[6] & 0x0F) | 0x40
        output[8] = (output[8] & 0x3F) | 0x80
        return UUID(uuid: (
            output[0], output[1], output[2], output[3], output[4], output[5], output[6], output[7],
            output[8], output[9], output[10], output[11], output[12], output[13], output[14], output[15]
        ))
    }
}

public enum EstimateCalibrationService {
    public static func suggestion(
        taskID: UUID,
        comparableDurations: [TimeInterval],
        now: Date = Date()
    ) -> EstimateCalibrationSuggestion? {
        // Very short starts/stops are setup noise, not an estimate sample.
        let evidence = comparableDurations.filter { $0 >= 5 * 60 }.sorted()
        guard evidence.count >= 3 else { return nil }
        let median = evidence[evidence.count / 2]
        let rounded = max(5 * 60, (median / (5 * 60)).rounded() * (5 * 60))
        return .init(
            taskID: taskID,
            suggestedDuration: rounded,
            evidenceSessionCount: evidence.count,
            observedMinimum: evidence.first ?? rounded,
            observedMaximum: evidence.last ?? rounded,
            generatedAt: now
        )
    }
}

public enum FocusSessionStateMachine {
    public static func applying(_ command: FocusSessionCommand, to session: FocusSessionV2) -> FocusSessionV2 {
        guard command.sessionID == session.id,
              session.appliedCommandIDs.contains(command.id) == false else { return session }

        var updated = session
        updated.appliedCommandIDs.insert(command.id)
        switch command.kind {
        case .pause:
            guard updated.state == .running else { return updated }
            updated.state = .paused
            updated.pausedAt = max(command.occurredAt, updated.startedAt)
            if command.pauseReason != .plannedEnd, updated.isStoppedAtPlannedEnd == false { updated.interruptionCount += 1 }
        case .resume:
            guard updated.state == .paused, let pausedAt = updated.pausedAt else { return updated }
            updated.addTimeIfSpent()
            updated.accumulatedPauseDuration += max(0, command.occurredAt.timeIntervalSince(pausedAt))
            updated.pausedAt = nil
            updated.state = .running
        case .end(let outcome):
            guard updated.state != .ended else { return updated }
            if let pausedAt = updated.pausedAt {
                updated.accumulatedPauseDuration += max(0, command.occurredAt.timeIntervalSince(pausedAt))
                updated.pausedAt = nil
            }
            updated.endedAt = max(command.occurredAt, updated.startedAt)
            updated.outcome = outcome
            updated.state = .ended
        case .extend:
            updated.addExtensionIfRunning(at: command.occurredAt)
        }
        return updated
    }
}

/// A process-local event stream emitted only after a canonical focus end command
/// has been durably saved. Subscribers may update projections or award XP, but
/// they never write another focus-session row.
public actor FocusCompletionReceiptEventStream {
    private var continuations: [UUID: AsyncStream<FocusExecutionReceipt>.Continuation] = [:]
    private var publishedSessionIDs: Set<UUID> = []

    public init() {}

    public func stream() -> AsyncStream<FocusExecutionReceipt> {
        let subscriberID = UUID()
        return AsyncStream { continuation in
            continuations[subscriberID] = continuation
            continuation.onTermination = { @Sendable _ in
                Task { await self.removeSubscriber(subscriberID) }
            }
        }
    }

    public func publish(_ receipt: FocusExecutionReceipt) {
        guard publishedSessionIDs.insert(receipt.sessionID).inserted else { return }
        for continuation in continuations.values {
            continuation.yield(receipt)
        }
    }

    private func removeSubscriber(_ id: UUID) {
        continuations[id] = nil
    }
}

/// The sole command surface for new focus UX. It owns companion recovery,
/// state-machine commands, completion receipts, and system-surface sync.
public actor FocusSessionCommands {
    /// Names a session for the Dynamic Island and the notification fallback.
    /// `nil` falls back to "Focus session". The activity's title is an
    /// immutable attribute, so it has to be right the first time the activity
    /// is requested, which happens here on `start`, not in the Plan store.
    public typealias TitleResolver = @Sendable (FocusSessionV2) async -> String?

    let repository: any FocusExecutionCoordinator
    let companionStore: FocusSessionCompanionStore
    private let titleResolver: TitleResolver?
    public let completionEvents: FocusCompletionReceiptEventStream
    // Actors are reentrant across repository awaits. A second surface joins
    // the original command, including its outcome, duration and receipt ID.
    private var endings: [UUID: Task<FocusExecutionReceipt, Error>] = [:]

    public init(
        repository: any FocusExecutionCoordinator,
        companionStore: FocusSessionCompanionStore = .shared,
        completionEvents: FocusCompletionReceiptEventStream = .init(),
        titleResolver: TitleResolver? = nil
    ) {
        self.repository = repository
        self.companionStore = companionStore
        self.completionEvents = completionEvents
        self.titleResolver = titleResolver
    }

    public func activeRecovery() async throws -> FocusSessionRecovery? {
        try await companionStore.purge()
        guard let session = try await repository.activeSession() else { return nil }
        let companion = try await companionStore.companion(sessionID: session.id)
        await synchronizePresentation(session)
        return .init(session: session, companion: companion)
    }

    public func start(_ request: FocusSessionStartRequest) async throws -> FocusSessionRecovery {
        if let active = try await repository.activeSession() {
            throw FocusSessionCommandError.alreadyActive(active.id)
        }
        let session = try await repository.start(
            taskID: request.taskID,
            timeBlockID: request.timeBlockID,
            targetDuration: request.mode.initialTargetDuration,
            at: request.startedAt
        )
        let initialPhase: FocusPomodoroPhase?
        if case let .pomodoro(focus, _, _) = request.mode {
            initialPhase = .init(
                kind: .focus,
                round: 1,
                phaseStartedAt: request.startedAt,
                phaseEndsAt: request.startedAt.addingTimeInterval(max(0, focus))
            )
        } else {
            initialPhase = nil
        }
        let companion = FocusSessionCompanion(
            sessionID: session.id,
            mode: request.mode,
            intention: request.intention,
            subtaskID: request.subtaskID,
            pomodoroPhase: initialPhase,
            createdAt: request.startedAt,
            updatedAt: request.startedAt
        )
        try await companionStore.save(companion, now: request.startedAt)
        FocusContinueLater.sessionStarted(taskID: session.taskID)
        await synchronizePresentation(session)
        return .init(session: session, companion: companion)
    }

    @discardableResult
    public func pause(
        sessionID: UUID,
        interruptionReason: String? = nil,
        at date: Date = Date(),
        commandID: UUID = UUID()
    ) async throws -> FocusSessionRecovery {
        if interruptionReason != nil {
            _ = try await companionStore.recordInterruption(
                sessionID: sessionID,
                reason: interruptionReason,
                at: date
            )
        }
        let known = try? await companionStore.companion(sessionID: sessionID, now: date)
        let session = try await repository.handle(.init(
            id: commandID, sessionID: sessionID, kind: .pause, occurredAt: date,
            pauseReason: interruptionReason == nil ? FocusPauseReason.automatic(at: date, companion: known) : nil
        ))
        let companion = try await companionStore.companion(sessionID: sessionID, now: date)
        await synchronizePresentation(session)
        return .init(session: session, companion: companion)
    }

    @discardableResult
    public func resume(
        sessionID: UUID,
        at date: Date = Date(),
        commandID: UUID = UUID()
    ) async throws -> FocusSessionRecovery {
        let before = try await repository.session(id: sessionID)
        let session = try await repository.handle(.init(
            id: commandID, sessionID: sessionID, kind: .resume, occurredAt: date
        ))
        // A phase ends at a date, so a pause has to move it.
        let companion = try await companionStore.resumePhase(from: before, to: session, at: date)
        await synchronizePresentation(session)
        return .init(session: session, companion: companion)
    }

    public func updateChecklist(
        sessionID: UUID,
        checkedSubtaskIDs: Set<UUID>,
        at date: Date = Date()
    ) async throws -> FocusSessionCompanion? {
        try await companionStore.updateChecklist(
            sessionID: sessionID,
            checkedSubtaskIDs: checkedSubtaskIDs,
            at: date
        )
    }

    public func advancePomodoro(
        sessionID: UUID,
        at date: Date = Date()
    ) async throws -> FocusSessionCompanion {
        guard var companion = try await companionStore.companion(sessionID: sessionID, now: date) else {
            throw FocusSessionCommandError.sessionNotFound(sessionID)
        }
        guard case let .pomodoro(focus, breakDuration, rounds) = companion.mode,
              let current = companion.pomodoroPhase else {
            throw FocusSessionCommandError.notPomodoro(sessionID)
        }
        let next: FocusPomodoroPhase
        switch current.kind {
        case .focus:
            next = .init(
                kind: .rest,
                round: current.round,
                phaseStartedAt: date,
                phaseEndsAt: date.addingTimeInterval(max(0, breakDuration))
            )
        case .rest:
            guard current.round < max(1, rounds) else {
                throw FocusSessionCommandError.pomodoroComplete(sessionID)
            }
            next = .init(
                kind: .focus,
                round: current.round + 1,
                phaseStartedAt: date,
                phaseEndsAt: date.addingTimeInterval(max(0, focus))
            )
        }
        companion.pomodoroPhase = next
        try await companionStore.save(companion, now: date)
        return companion
    }

    public func end(
        sessionID: UUID,
        outcome: FocusCompletionOutcome,
        at date: Date = Date(),
        commandID: UUID = UUID()
    ) async throws -> FocusExecutionReceipt {
        if let ending = endings[sessionID] { return try await ending.value }
        let ending = Task {
            try await finishOnce(sessionID: sessionID, outcome: outcome, at: date, commandID: commandID)
        }
        endings[sessionID] = ending
        defer { endings[sessionID] = nil }
        return try await ending.value
    }

    private func finishOnce(
        sessionID: UUID, outcome: FocusCompletionOutcome, at date: Date, commandID: UUID
    ) async throws -> FocusExecutionReceipt {
        guard let existing = try await repository.session(id: sessionID) else {
            throw FocusSessionCommandError.sessionNotFound(sessionID)
        }
        if existing.state == .ended {
            return try receipt(for: existing, id: commandID)
        }
        let ended = try await repository.handle(.init(
            id: commandID,
            sessionID: sessionID,
            kind: .end(outcome),
            occurredAt: date
        ))
        FocusContinueLater.sessionEnded(taskID: ended.taskID, outcome: ended.outcome ?? outcome)
        try await companionStore.markCompleted(sessionID: sessionID, at: date)
        let receipt = try receipt(for: ended, id: commandID)
        await synchronizePresentation(ended)
        await completionEvents.publish(receipt)
        return receipt
    }

    public func saveReflection(
        sessionID: UUID,
        energyAfter: Int?,
        note: String?
    ) async throws -> FocusExecutionReceipt {
        let session = try await repository.updateReflection(
            sessionID: sessionID,
            energyAfter: energyAfter,
            reflection: note
        )
        return try receipt(
            for: session,
            id: session.appliedCommandIDs.sorted(by: { $0.uuidString < $1.uuidString }).last ?? session.id
        )
    }

    func synchronizePresentation(_ session: FocusSessionV2) async {
        let title = await Self.presentationTitle(for: session, companion: try? await companionStore.companion(sessionID: session.id), resolver: titleResolver)
        _ = await FocusLiveActivityCoordinator.shared.synchronize(session: session, title: title)
        await FocusNotificationFallbackCoordinator.shared.synchronize(session: session, title: title)
    }
}

public extension PlanMutation {
    var inverse: PlanMutation {
        switch self {
        case .saveTaskMetadata(let before, let after):
            .saveTaskMetadata(before: after, after: before)
        case .saveTimeBlock(let before, let after):
            if let before { .saveTimeBlock(before: after, after: before) }
            else { .deleteTimeBlock(after) }
        case .deleteTimeBlock(let block):
            .saveTimeBlock(before: nil, after: block)
        case .setTaskCompletion(let taskID, let before, let after):
            .setTaskCompletion(taskID: taskID, before: after, after: before)
        case .batch(let mutations):
            .batch(mutations.reversed().map(\.inverse))
        case .setTaskMoveState(let id, let before, let after): .setTaskMoveState(taskID: id, before: after, after: before)
        }
    }
}
