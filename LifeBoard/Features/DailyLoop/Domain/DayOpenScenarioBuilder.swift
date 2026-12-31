import Foundation

/// One candidate for today, in the order the morning should read it.
public struct DayOpenCandidate: Identifiable, Hashable, Sendable {
    public enum Origin: String, Codable, Hashable, Sendable {
        /// Named by last night's close as today's first thing.
        case anchor
        /// Open today for any other reason.
        case standing
    }

    public var id: UUID { task.id }
    public let task: PlanningTaskSummary
    public let origin: Origin

    public init(task: PlanningTaskSummary, origin: Origin) {
        self.task = task
        self.origin = origin
    }
}

/// Turns "yes, this is today" into one `PlanningScenario`.
///
/// The morning is a **confirmation**, not an authoring session: the proposal is
/// already computed from what the evening decided, and the primary action agrees
/// with it. Editing exists, but it is secondary — a person who is already moving
/// will not compose a day, and a screen that asks them to will be skipped until
/// it is deleted.
///
/// Mirrors `DayCloseScenarioBuilder` exactly so both ends of the loop produce
/// the same shape of record: one day-scoped `receiptSource`, one batch, one Undo.
public enum DayOpenScenarioBuilder {
    /// How many tasks a morning picks in advance.
    ///
    /// Three, not "everything that carried". A proposal long enough to need
    /// scrolling is a backlog, and agreeing to a backlog is not a commitment.
    public static let proposalLimit = 3

    public static func receiptSource(for day: PlanningDay) -> String {
        String(
            format: "planning.scenario.dayOpen.%04d-%02d-%02d",
            day.year,
            day.month,
            day.day
        )
    }

    /// Every task open today, in the order the morning lists them.
    public static func candidates(
        tasks: [PlanningTaskSummary],
        anchorTaskID: UUID?,
        day: PlanningDay,
        calendar: Calendar = .current
    ) -> [DayOpenCandidate] {
        guard let start = day.startDate(calendar: calendar) else { return [] }
        let ranked = DayOpenOrder.ranked(tasks, anchorTaskID: anchorTaskID, day: start, calendar: calendar)
        return ranked.map { DayOpenCandidate(task: $0, origin: $0.id == anchorTaskID ? .anchor : .standing) }
    }

    /// The ones picked in advance: the first few that can be done today.
    /// Waiting, paused and set-aside tasks are never picked for the person.
    public static func proposal(
        tasks: [PlanningTaskSummary],
        anchorTaskID: UUID?,
        day: PlanningDay,
        limit: Int = proposalLimit,
        calendar: Calendar = .current
    ) -> [DayOpenCandidate] {
        let doable = candidates(tasks: tasks, anchorTaskID: anchorTaskID, day: day, calendar: calendar)
            .filter { FromEarlier.isSetAside($0.task.metadata) == false }
        return Array(doable.prefix(max(0, limit)))
    }

    /// Builds the commitment.
    ///
    /// - Parameters:
    ///   - selected: what the person agreed to, in display order. `pinOrder`
    ///     follows that order so today opens reading the way it was confirmed.
    ///   - day: today.
    public static func make(
        selected: [PlanningTaskSummary],
        day: PlanningDay,
        snapshot: PlanDaySnapshot,
        now: Date = Date()
    ) -> PlanningScenario {
        // Deduplicated defensively: the same one-mutation-per-task invariant the
        // close builder holds, for the same reason — a legible diff and a single
        // touched record per row.
        var seen: Set<UUID> = []
        let ordered = selected.filter { seen.insert($0.id).inserted }

        let mutations: [PlanMutation] = ordered.enumerated().map { index, task in
            var after = task.metadata
            after.planningDay = day
            after.commitmentLevel = .mustDo
            after.pinOrder = index
            after.unscheduledDisposition = .inbox
            after.updatedAt = now
            return .saveTaskMetadata(before: task.metadata, after: after)
        }

        var preview = snapshot
        let selectedIDs = Set(ordered.map(\.id))
        preview.unscheduledTasks.removeAll { selectedIDs.contains($0.id) }
        preview.plannedTasks.append(contentsOf: ordered.map { task in
            var copy = task
            copy.metadata.planningDay = day
            copy.metadata.commitmentLevel = .mustDo
            return copy
        })

        return PlanningScenario(
            source: .dayOpen,
            receiptSource: receiptSource(for: day),
            touchedRecords: ordered.map {
                PlanningTouchedRecord(kind: "task", recordID: $0.id, version: $0.metadata.updatedAt)
            },
            proposedMutations: mutations,
            diff: diff(for: ordered),
            preview: preview,
            // A morning may be committed to as-is, including empty. Refusing to
            // record an intentionally clear day would mean the ledger only ever
            // remembers busy ones.
            validationIssues: [],
            createdAt: now
        )
    }

    // Proposal fidelity is intentionally not encoded into this authoritative
    // scenario payload. `DayCloseStore` records it after apply in the local-only
    // `DayOpenProposalSignalStore`, keyed by the resulting receipt ID. That
    // preserves source-string and payload compatibility while letting Undo
    // exclude evidence by joining sidecars only to currently applied receipts.

    private static func diff(for tasks: [PlanningTaskSummary]) -> [PlanningScenarioDiff] {
        guard tasks.isEmpty == false else {
            return [PlanningScenarioDiff(title: String(localized: "Today stays open"), after: String(localized: "No tasks"))]
        }
        return [
            PlanningScenarioDiff(
                title: tasks.count == 1 ? String(localized: "1 task for today") : String(localized: "\(tasks.count) tasks for today"),
                after: tasks.map(\.title).joined(separator: ", ")
            )
        ]
    }
}
