import Foundation
import LifeBoardDomain
import SwiftUI

/// What the week's screens need. The shell injects it, because files under
/// Features/ may not reach for the composition root.
struct WeeklyFlowCapability: Sendable {
    let repository: any WeeklyFlowRepository

    func weeks(now: Date = Date()) -> WeeklyFlowWeeks {
        WeeklyFlowWeeks.resolve(now: now, weekStartsOn: WorkspacePreferencesStore.shared.load().weekStartsOn)
    }
}

extension EnvironmentValues {
    @Entry var weeklyFlow: WeeklyFlowCapability? = nil
}

/// Holds one sitting of the week: loads it, keeps the words, saves it once.
@MainActor
@Observable
final class WeeklyFlowStore {
    enum Phase: Equatable {
        case loading
        case failed
        case ready
    }

    private(set) var phase: Phase = .loading
    private(set) var flow = WeeklyFlow(unfinished: [])
    private(set) var lines: [WeeklyReflectionLine] = []
    private(set) var tasks: [PlanningTaskSummary] = []
    private(set) var goals: [WeeklyGoal] = []
    private(set) var saved: WeeklyReviewSaved?
    /// Set when the last save did not take; the decisions are all still there.
    private(set) var couldNotSave = false
    var wins = ""
    var blockers = ""
    var lessons = ""
    var smallest = ""
    var protected = ""
    /// Nil until the person picks one: a rating nobody gave is not a 3.
    var rating: Int?
    private(set) var followUp: WeeklyFollowUp?
    private(set) var notes: [ReflectionNote] = []
    /// Set when an answer or a note in More could not be saved.
    private(set) var couldNotSaveExtra = false

    let weeks: WeeklyFlowWeeks
    private let repository: any WeeklyFlowRepository
    private var changedGoals: [UUID: WeeklyOutcomeStatus] = [:]

    init(repository: any WeeklyFlowRepository, weeks: WeeklyFlowWeeks) {
        self.repository = repository
        self.weeks = weeks
    }

    var focus: String {
        get { flow.focus }
        set { flow.focus = newValue }
    }

    func load() async {
        phase = .loading
        do {
            let facts = try await repository.facts(for: weeks)
            tasks = facts.unfinished
            goals = facts.goals
            lines = WeeklyReflectionLines.lines(for: facts.records)
            wins = facts.draft?.wins ?? ""
            blockers = facts.draft?.blockers ?? ""
            lessons = facts.draft?.lessons ?? ""
            smallest = WeeklyFocusNote.smallest(in: facts.draft?.nextWeekPrepNotes) ?? ""
            protected = WeeklyFocusNote.protected(in: facts.draft?.nextWeekPrepNotes) ?? ""
            rating = facts.draft?.perceivedWeekRating
            followUp = facts.followUp
            notes = facts.notes
            changedGoals = facts.draft?.outcomeStatuses ?? [:]
            for index in goals.indices {
                if let status = changedGoals[goals[index].id] { goals[index].status = status }
            }
            flow = WeeklyFlow(
                unfinished: facts.unfinished.map(\.id),
                decisions: facts.draft?.taskDecisions ?? [:],
                focus: WeeklyFocusNote.focus(in: facts.draft?.nextWeekPrepNotes) ?? facts.focus ?? ""
            )
            phase = .ready
        } catch {
            logError(event: "weekly_review_load_unavailable", message: "Could not load the week to review", fields: ["error": String(describing: error)])
            phase = .failed
        }
    }

    func next() { flow.handle(.next) }
    func back() { flow.handle(.back) }
    func allToNextWeek() { flow.handle(.allToNextWeek) }

    func decision(for id: UUID) -> WeeklyReviewTaskDisposition? { flow.decisions[id] }

    func choose(_ disposition: WeeklyReviewTaskDisposition, for id: UUID) {
        flow.handle(.choose(id, disposition))
    }

    func setStatus(_ status: WeeklyOutcomeStatus, for id: UUID) {
        guard let index = goals.firstIndex(where: { $0.id == id }) else { return }
        goals[index].status = status
        changedGoals[id] = status
    }

    /// Whether the review was saved. A second tap while saving does nothing.
    @discardableResult
    func commit(now: Date = Date()) async -> Bool {
        guard flow.step == .sort else { return false }
        flow.handle(.commit)
        couldNotSave = false
        let entry = WeeklyReviewEntry(
            wins: WeeklyFocusNote.text(wins),
            blockers: WeeklyFocusNote.text(blockers),
            focus: WeeklyFocusNote.text(flow.focus),
            smallest: WeeklyFocusNote.text(smallest),
            protected: WeeklyFocusNote.text(protected),
            lessons: WeeklyFocusNote.text(lessons),
            rating: rating,
            decisions: flow.decisions,
            goalStatuses: changedGoals
        )
        do {
            let result = try await repository.finish(entry, weeks: weeks, now: now)
            saved = result
            flow.handle(.saved(moved: result.move.taskIDs.count))
            return true
        } catch {
            logError(event: "weekly_review_unsaved", message: "Could not save the weekly review", fields: ["error": String(describing: error)])
            couldNotSave = true
            flow.handle(.couldNotSave)
            return false
        }
    }

    /// Puts the moves, the focus and the review back, and returns to Sort with
    /// every decision still made.
    func undoReview() async -> Bool {
        guard let saved else { return false }
        do {
            try await repository.reopen(saved, weeks: weeks)
            self.saved = nil
            flow.handle(.reviewUndone)
            await keepDraft()
            return true
        } catch {
            logError(event: "weekly_review_undo_unsaved", message: "Could not undo the weekly review", fields: ["error": String(describing: error)])
            return false
        }
    }

    /// How many things More holds.
    var moreCount: Int { followUp == nil ? 5 : 6 }

    func answerFollowUp(_ outcome: FrictionFindingOutcome) async -> Bool {
        guard let current = followUp else { return false }
        do {
            followUp = try await repository.answer(current, outcome)
            couldNotSaveExtra = false
            return true
        } catch {
            return couldNotSaveExtra(error)
        }
    }

    func planForNote() async -> UUID? {
        do {
            let id = try await repository.planForNote(weeks)
            couldNotSaveExtra = false
            return id
        } catch {
            _ = couldNotSaveExtra(error)
            return nil
        }
    }

    /// The composer shows its own failure.
    func saveNote(_ note: ReflectionNote) async -> Result<ReflectionNote, Error> {
        do {
            let saved = try await repository.saveNote(note)
            notes.insert(saved, at: 0)
            return .success(saved)
        } catch {
            return .failure(error)
        }
    }

    private func couldNotSaveExtra(_ error: Error) -> Bool {
        logError(event: "weekly_review_extra_unsaved", message: "Could not save an extra weekly answer", fields: ["error": String(describing: error)])
        couldNotSaveExtra = true
        return false
    }

    func planned(placed: Int) { flow.handle(.finish(placed: placed)) }

    /// What leaving the screen must not lose.
    var draft: WeeklyReviewDraft {
        WeeklyReviewDraft(
            weekStartDate: weeks.reviewed.start,
            wins: WeeklyFocusNote.text(wins),
            blockers: WeeklyFocusNote.text(blockers),
            lessons: WeeklyFocusNote.text(lessons),
            nextWeekPrepNotes: WeeklyFocusNote.note(focus: flow.focus, smallest: smallest, protected: protected),
            perceivedWeekRating: rating,
            taskDecisions: flow.decisions,
            outcomeStatuses: changedGoals,
            // Constant, so equal words make equal drafts.
            updatedAt: weeks.reviewed.start
        )
    }

    func keepDraft() async {
        guard phase == .ready, flow.step < .commit else { return }
        await repository.saveDraft(draft)
    }
}
