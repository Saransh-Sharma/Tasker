import Foundation
import LifeBoardDomain

/// A goal and how far its tasks got.
struct WeeklyGoal: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    var status: WeeklyOutcomeStatus
    let tasksDone: Int
    let taskCount: Int
}

/// Everything step 1 and step 2 show.
struct WeeklyReviewFacts: Equatable, Sendable {
    var records = WeeklyRecords()
    var unfinished: [PlanningTaskSummary] = []
    var openMoves: [UUID: MovableTask] = [:]
    var goals: [WeeklyGoal] = []
    var draft: WeeklyReviewDraft?
    var focus: String?
    var followUp: WeeklyFollowUp?
    var notes: [ReflectionNote] = []
}

/// An earlier answer about why a task kept moving, and whether it is time to
/// ask if the fix helped.
struct WeeklyFollowUp: Identifiable, Equatable, Sendable {
    let finding: FrictionFinding
    let taskTitle: String?

    var id: UUID { finding.id }
    func isDue(now: Date = Date()) -> Bool { finding.reviewAfter <= now }
}

enum WeeklySortConflict: Error {
    case changed
}

/// What the person decided, ready to save.
struct WeeklyReviewEntry: Equatable, Sendable {
    var wins: String?
    var blockers: String?
    var focus: String?
    var smallest: String?
    var protected: String?
    var lessons: String?
    var rating: Int?
    var decisions: [UUID: WeeklyReviewTaskDisposition] = [:]
    var goalStatuses: [UUID: WeeklyOutcomeStatus] = [:]
    var expected: [UUID: MovableTask] = [:]
}

/// A saved review and what its Undo puts back.
struct WeeklyReviewSaved: Equatable, Sendable {
    let move: MoveResult
    let review: WeeklyReview
    let reviewBefore: WeeklyReview?
    let planBefore: WeeklyPlan
    let outcomesBefore: [WeeklyOutcome]
    let focusBefore: String?
    let wroteFocus: Bool
}

protocol WeeklyFlowRepository: Sendable {
    func door(for weeks: WeeklyFlowWeeks) async throws -> (door: WeeklyDoor, fact: String?)
    func facts(for weeks: WeeklyFlowWeeks) async throws -> WeeklyReviewFacts
    func saveDraft(_ draft: WeeklyReviewDraft) async
    func finish(_ entry: WeeklyReviewEntry, weeks: WeeklyFlowWeeks, now: Date) async throws -> WeeklyReviewSaved
    func reopen(_ saved: WeeklyReviewSaved, weeks: WeeklyFlowWeeks) async throws
    /// The focus for a week that has none of its own yet: the one its review
    /// was given, including reviews saved in the old format.
    func focus(for weeks: WeeklyFlowWeeks) async throws -> String?
    /// Saves the answer; returns the next follow-up still open.
    func answer(_ followUp: WeeklyFollowUp, _ outcome: FrictionFindingOutcome) async throws -> WeeklyFollowUp?
    /// The plan a new note links to, made if the week has none.
    func planForNote(_ weeks: WeeklyFlowWeeks) async throws -> UUID
    func saveNote(_ note: ReflectionNote) async throws -> ReflectionNote
}

struct StoredWeeklyFlowRepository: WeeklyFlowRepository {
    let plans: any WeeklyPlanRepositoryProtocol
    let outcomes: any WeeklyOutcomeRepositoryProtocol
    let reviews: any WeeklyReviewRepositoryProtocol
    let completeReview: CompleteWeeklyReviewUseCase
    let drafts: any WeeklyReviewDraftStoreProtocol
    let tasks: any TaskDefinitionRepositoryProtocol
    let planning: any PlanningProjectionRepository & PlanningMutationRepository
    let moves: MoveTaskUseCase
    let notes: any ReflectionNoteRepositoryProtocol
    let friction: (any FrictionFindingRepositoryProtocol)?
    let sources: Sources

    /// Records that live outside tasks and plans. Each is optional reading: a
    /// source that cannot be read leaves its line out.
    struct Sources: Sendable {
        var habits: @Sendable (DateInterval) async -> [WeeklyRecords.Habit] = { _ in [] }
        var focus: @Sendable (DateInterval) async -> [WeeklyRecords.Focus] = { _ in [] }
        var moods: @Sendable (DateInterval) async -> [WeeklyRecords.Mood] = { _ in [] }
        var reviewSaved: @Sendable (_ weekStart: Date, _ putAside: Int) -> Void = { _, _ in }
        var noteSaved: @Sendable (ReflectionNote) -> Void = { _ in }
    }

    private var calendar: Calendar { moves.calendar }

    // MARK: Reading

    func door(for weeks: WeeklyFlowWeeks) async throws -> (door: WeeklyDoor, fact: String?) {
        if try await isReviewed(weeks) { return (.plan, nil) }
        let records = await records(in: weeks.reviewed)
        let hasRecords = if records.isEmpty { try await unfinished(before: weeks.reviewed.end).isEmpty == false } else { true }
        let door = WeeklyDoor.next(isReviewed: false, hasRecords: hasRecords)
        return (door, door == .review ? WeeklyReflectionLines.summary(for: records) : nil)
    }

    func facts(for weeks: WeeklyFlowWeeks) async throws -> WeeklyReviewFacts {
        async let records = records(in: weeks.reviewed)
        let plan = try await plan(startingAt: weeks.reviewed.start)
        let review = try await review(of: plan)
        var facts = WeeklyReviewFacts()
        facts.unfinished = try await unfinished(before: weeks.reviewed.end)
        let open = try await moves.tasks(ids: facts.unfinished.map(\.id))
        facts.openMoves = Dictionary(uniqueKeysWithValues: open.map { ($0.id, $0) })
        facts.goals = try await goals(of: plan)
        facts.focus = try await focus(for: weeks)
        facts.draft = try await callback { drafts.fetchDraft(weekStartDate: weeks.reviewed.start, completion: $0) }
            ?? review.map {
                WeeklyReviewDraft(
                    weekStartDate: weeks.reviewed.start, wins: $0.wins, blockers: $0.blockers, lessons: $0.lessons,
                    nextWeekPrepNotes: $0.nextWeekPrepNotes, perceivedWeekRating: $0.perceivedWeekRating
                )
            }
        facts.notes = await notes(of: plan, in: weeks.reviewed)
        facts.followUp = await followUp()
        facts.records = await records
        return facts
    }

    func focus(for weeks: WeeklyFlowWeeks) async throws -> String? {
        if let own = try await plan(startingAt: weeks.planned.start)?.focusStatement.flatMap(WeeklyFocusNote.text) {
            return own
        }
        let reviewed = try await plan(startingAt: weeks.reviewed.start)
        return WeeklyFocusNote.focus(in: try await review(of: reviewed)?.nextWeekPrepNotes)
    }

    private func isReviewed(_ weeks: WeeklyFlowWeeks) async throws -> Bool {
        guard let plan = try await plan(startingAt: weeks.reviewed.start) else { return false }
        if plan.reviewStatus == .completed { return true }
        return try await review(of: plan)?.completedAt != nil
    }

    private func records(in week: DateInterval) async -> WeeklyRecords {
        async let habits = sources.habits(week)
        async let focus = sources.focus(week)
        async let moods = sources.moods(week)
        let done = (try? await TaskCompletionDayReader(tasks: tasks).completions(on: week)) ?? []
        return WeeklyRecords(
            finished: done.map { .init(taskID: $0.id, title: $0.title, at: $0.completedAt) },
            habits: await habits,
            focus: await focus,
            moods: await moods
        )
    }

    /// Open work whose day falls before the planned week, oldest first. A task
    /// with no day was never this week's, so it is not asked about.
    private func unfinished(before end: Date) async throws -> [PlanningTaskSummary] {
        try await planning.fetchOpenPlanningTasks()
            .filter { task in
                guard task.metadata.unscheduledDisposition == .inbox,
                      task.metadata.availability == .actionable,
                      let day = day(of: task) else { return false }
                return day < end
            }
            .sorted { lhs, rhs in
                let left = day(of: lhs) ?? .distantFuture, right = day(of: rhs) ?? .distantFuture
                return left == right ? lhs.title < rhs.title : left < right
            }
    }

    private func day(of task: PlanningTaskSummary) -> Date? {
        task.metadata.planningDay?.startDate(calendar: calendar) ?? task.scheduledStartAt ?? task.dueDate
    }

    private func goals(of plan: WeeklyPlan?) async throws -> [WeeklyGoal] {
        guard let plan else { return [] }
        let stored: [WeeklyOutcome] = try await callback { outcomes.fetchOutcomes(weeklyPlanID: plan.id, completion: $0) }
        var goals: [WeeklyGoal] = []
        for outcome in stored.sorted(by: { $0.orderIndex < $1.orderIndex }) {
            let linked: [TaskDefinition] = try await callback {
                tasks.fetchAll(query: TaskDefinitionQuery(includeCompleted: true, weeklyOutcomeID: outcome.id), completion: $0)
            }
            goals.append(WeeklyGoal(
                id: outcome.id,
                title: outcome.title,
                status: outcome.status,
                tasksDone: linked.filter(\.isComplete).count,
                taskCount: linked.count
            ))
        }
        return goals
    }

    /// The one whose answer is due first.
    private func followUp() async -> WeeklyFollowUp? {
        guard let friction else { return nil }
        let findings: [FrictionFinding] = (try? await callback {
            friction.fetchFindings(query: FrictionFindingQuery(outcomes: [.pending], limit: 8), completion: $0)
        }) ?? []
        guard let first = findings.min(by: { $0.reviewAfter < $1.reviewAfter }) else { return nil }
        let task: TaskDefinition?? = try? await callback { tasks.fetchTaskDefinition(id: first.taskID, completion: $0) }
        return WeeklyFollowUp(finding: first, taskTitle: (task ?? nil)?.title)
    }

    /// Notes linked to the week, and the lines written when its days closed.
    private func notes(of plan: WeeklyPlan?, in week: DateInterval) async -> [ReflectionNote] {
        var found: [ReflectionNote] = []
        if let plan {
            found = (try? await callback {
                notes.fetchNotes(query: ReflectionNoteQuery(linkedWeeklyPlanID: plan.id, limit: 12), completion: $0)
            }) ?? []
        }
        let closes: [ReflectionNote] = (try? await callback {
            notes.fetchNotes(query: ReflectionNoteQuery(kinds: [.dayClose], limit: 21), completion: $0)
        }) ?? []
        found += closes.filter { $0.createdAt >= week.start && $0.createdAt < week.end }
        return found.filter { $0.noteText.isEmpty == false }.sorted { $0.createdAt > $1.createdAt }
    }

    private func plan(startingAt start: Date) async throws -> WeeklyPlan? {
        try await callback { plans.fetchPlan(forWeekStarting: start, completion: $0) }
    }

    private func review(of plan: WeeklyPlan?) async throws -> WeeklyReview? {
        guard let plan else { return nil }
        return try await callback { reviews.fetchReview(weeklyPlanID: plan.id, completion: $0) }
    }

    // MARK: Writing

    func saveDraft(_ draft: WeeklyReviewDraft) async {
        let saved: WeeklyReviewDraft? = try? await callback { drafts.saveDraft(draft, completion: $0) }
        if saved == nil {
            logError(event: "weekly_draft_unsaved", message: "Could not keep a weekly review draft", fields: [:])
        }
    }

    /// Moves first, because they have an Undo of their own: a review that then
    /// cannot be saved takes them back, and nothing has changed.
    func finish(_ entry: WeeklyReviewEntry, weeks: WeeklyFlowWeeks, now: Date) async throws -> WeeklyReviewSaved {
        let move = try await move(entry.decisions, expected: entry.expected, weeks: weeks, now: now)
        do {
            return try await saveReview(entry, weeks: weeks, move: move, now: now)
        } catch {
            try await moves.undo(move)
            throw error
        }
    }

    func reopen(_ saved: WeeklyReviewSaved, weeks: WeeklyFlowWeeks) async throws {
        try await moves.undo(saved.move)
        var review = saved.reviewBefore ?? saved.review
        if saved.reviewBefore == nil { review.completedAt = nil }
        let _: WeeklyReview = try await callback { [review] in reviews.saveReview(review, completion: $0) }
        let _: WeeklyPlan = try await callback { plans.savePlan(saved.planBefore, completion: $0) }
        for outcome in saved.outcomesBefore {
            let _: WeeklyOutcome = try await callback { outcomes.saveOutcome(outcome, completion: $0) }
        }
        if saved.wroteFocus { try await writeFocus(saved.focusBefore, weeks: weeks) }
    }

    private func move(
        _ decisions: [UUID: WeeklyReviewTaskDisposition],
        expected: [UUID: MovableTask],
        weeks: WeeklyFlowWeeks,
        now: Date
    ) async throws -> MoveResult {
        let ids = decisions.keys.sorted { $0.uuidString < $1.uuidString }
        guard ids.isEmpty == false else { return .unchanged }
        let current = try await moves.tasks(ids: ids)
        // The preview and its Undo must describe exactly this set, even
        // if another window has moved or completed one of the tasks.
        guard current.count == ids.count, current.allSatisfy({ task in
            let date = task.planning.planningDay?.startDate(calendar: calendar)
                ?? task.state.scheduledStartAt ?? task.state.dueDate
            return (expected.isEmpty || expected[task.id] == task) && !task.isComplete
                && task.planning.unscheduledDisposition == .inbox && task.planning.availability == .actionable
                && (date ?? .distantFuture) < weeks.reviewed.end
        }) else { throw WeeklySortConflict.changed }
        let change = WeeklySortMoves.change(
            for: current,
            decisions: decisions,
            nextWeek: weeks.firstPlannableDay(now: now, calendar: calendar),
            rule: TaskMoveRule(now: now, calendar: calendar)
        )
        guard change.mutations.isEmpty == false else { return .unchanged }
        let blocks = try await moves.blocksFollowing(change.mutations, now: now)
        let text = change.taskIDs.count == 1
            ? String(localized: "1 task moved")
            : String(localized: "\(change.taskIDs.count) tasks moved")
        let receipt = try await planning.prepare(
            .batch(change.mutations + blocks), source: MoveTaskUseCase.receiptSource, summary: text
        )
        try await planning.apply(receiptID: receipt.id)
        // Home, reminders and widgets reload on this, as after any other move.
        let payload = HomeTaskMutationPayload(reason: .bulkChanged, source: "weeklyFlow", taskID: nil)
        TaskNotificationDispatcher.postOnMain(name: .homeTaskMutation, userInfo: payload.userInfo)
        return MoveResult(receiptID: receipt.id, receiptText: text, taskIDs: change.taskIDs)
    }

    private func saveReview(
        _ entry: WeeklyReviewEntry,
        weeks: WeeklyFlowWeeks,
        move: MoveResult,
        now: Date
    ) async throws -> WeeklyReviewSaved {
        let plan = try await planToReview(startingAt: weeks.reviewed.start, now: now)
        let before = try await review(of: plan)
        let outcomesBefore: [WeeklyOutcome] = try await callback {
            outcomes.fetchOutcomes(weeklyPlanID: plan.id, completion: $0)
        }
        let request = CompleteWeeklyReviewRequest(
            weeklyPlanID: plan.id,
            wins: entry.wins,
            blockers: entry.blockers,
            lessons: entry.lessons,
            nextWeekPrepNotes: WeeklyFocusNote.note(
                focus: entry.focus, smallest: entry.smallest, protected: entry.protected
            ),
            perceivedWeekRating: entry.rating,
            taskDecisions: entry.decisions
                .map { WeeklyReviewTaskDecision(taskID: $0.key, disposition: $0.value) }
                .sorted { $0.taskID.uuidString < $1.taskID.uuidString },
            outcomeStatusesByOutcomeID: entry.goalStatuses,
            completedAt: now,
            // The moves are already saved, under their own receipt.
            mutationMode: .recordOnly
        )
        let focusBefore = try await self.plan(startingAt: weeks.planned.start)?.focusStatement
        let writesFocus = entry.focus != focusBefore.flatMap(WeeklyFocusNote.text)
        if writesFocus { try await writeFocus(entry.focus, weeks: weeks) }
        let result: CompleteWeeklyReviewResult
        do {
            result = try await callback { completeReview.execute(request: request, completion: $0) }
        } catch {
            if writesFocus { try await writeFocus(focusBefore, weeks: weeks) }
            throw error
        }
        let _: Void? = try? await callback { drafts.clearDraft(weekStartDate: weeks.reviewed.start, completion: $0) }
        sources.reviewSaved(weeks.reviewed.start, entry.decisions.values.filter { $0 != .carry }.count)
        return WeeklyReviewSaved(
            move: move,
            review: result.review,
            reviewBefore: before,
            planBefore: plan,
            outcomesBefore: outcomesBefore,
            focusBefore: focusBefore,
            wroteFocus: writesFocus
        )
    }

    func answer(_ followUp: WeeklyFollowUp, _ outcome: FrictionFindingOutcome) async throws -> WeeklyFollowUp? {
        guard let friction else { return nil }
        var finding = followUp.finding
        finding.outcome = outcome
        finding.updatedAt = Date()
        let _: FrictionFinding = try await callback { [finding] in friction.saveFinding(finding, completion: $0) }
        return await self.followUp()
    }

    func planForNote(_ weeks: WeeklyFlowWeeks) async throws -> UUID {
        try await planToReview(startingAt: weeks.reviewed.start, now: Date()).id
    }

    func saveNote(_ note: ReflectionNote) async throws -> ReflectionNote {
        let saved: ReflectionNote = try await callback { notes.saveNote(note, completion: $0) }
        sources.noteSaved(saved)
        return saved
    }

    /// A review hangs off a plan. A week that was never planned gets an empty
    /// one, so it can still be looked back at.
    private func planToReview(startingAt start: Date, now: Date) async throws -> WeeklyPlan {
        if let stored = try await plan(startingAt: start) { return stored }
        return try await callback { plans.savePlan(emptyPlan(startingAt: start, now: now), completion: $0) }
    }

    private func writeFocus(_ focus: String?, weeks: WeeklyFlowWeeks) async throws {
        var plan = try await plan(startingAt: weeks.planned.start)
            ?? emptyPlan(startingAt: weeks.planned.start, now: Date())
        plan.focusStatement = focus
        let _: WeeklyPlan = try await callback { [plan] in plans.savePlan(plan, completion: $0) }
    }

    private func emptyPlan(startingAt start: Date, now: Date) -> WeeklyPlan {
        WeeklyPlan(
            weekStartDate: start,
            weekEndDate: calendar.date(byAdding: .day, value: 6, to: start) ?? start,
            createdAt: now,
            updatedAt: now
        )
    }

    private func callback<Value: Sendable>(
        _ start: (@escaping @Sendable (Result<Value, Error>) -> Void) -> Void
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            start { continuation.resume(with: $0) }
        }
    }
}
