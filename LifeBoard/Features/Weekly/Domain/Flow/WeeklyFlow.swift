import Foundation
import LifeBoardDomain

/// What Plan › Week offers next: one door, never two.
enum WeeklyDoor: Equatable, Sendable {
    case review
    case plan

    /// A week nobody recorded anything in has nothing to look back at, so a
    /// new person starts by planning.
    static func next(isReviewed: Bool, hasRecords: Bool) -> WeeklyDoor {
        isReviewed || hasRecords == false ? .plan : .review
    }

    var title: String {
        switch self {
        case .review: String(localized: "Review week")
        case .plan: String(localized: "Plan week")
        }
    }
}

/// The week a review looks back at and the week planned after it.
struct WeeklyFlowWeeks: Equatable, Sendable {
    /// Seven days; the end is the first moment of the planned week.
    let reviewed: DateInterval
    let planned: DateInterval

    /// In the last two days of a week that week is due for review and the next
    /// one is planned: the window Home's weekly card uses. Earlier in the week
    /// the one before is due, and planning is about the week in progress.
    static func resolve(
        now: Date,
        weekStartsOn: Weekday,
        calendar: Calendar = .current
    ) -> WeeklyFlowWeeks {
        let current = XPCalculationService.startOfWeek(for: now, startingOn: weekStartsOn, calendar: calendar)
        let next = moved(current, by: 7, calendar)
        return calendar.startOfDay(for: now) >= moved(next, by: -2, calendar)
            ? planning(from: next, calendar: calendar)
            : planning(from: current, calendar: calendar)
    }

    static func planning(from plannedStart: Date, calendar: Calendar) -> WeeklyFlowWeeks {
        WeeklyFlowWeeks(
            reviewed: DateInterval(start: moved(plannedStart, by: -7, calendar), end: plannedStart),
            planned: DateInterval(start: plannedStart, end: moved(plannedStart, by: 7, calendar))
        )
    }

    /// Where "Next week" puts a task: the planned week's first day still ahead.
    func firstPlannableDay(now: Date, calendar: Calendar) -> Date {
        max(planned.start, calendar.startOfDay(for: now))
    }

    private static func moved(_ date: Date, by days: Int, _ calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }
}

enum WeeklyFlowStep: Int, CaseIterable, Comparable, Sendable {
    case lookBack
    case sort
    case commit
    case plan
    case done

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The week in five steps, as a value: what is decided, what was saved, and
/// what the next button says. Saving is the caller's; it reports back here.
struct WeeklyFlow: Equatable, Sendable {
    enum Event: Equatable, Sendable {
        case next
        case back
        case allToNextWeek
        case bulk(WeeklyReviewTaskDisposition, excluding: Set<UUID>)
        case choose(UUID, WeeklyReviewTaskDisposition)
        case commit
        case saved(moved: Int)
        case couldNotSave
        case reviewUndone
        case finish(placed: Int)
    }

    private(set) var step: WeeklyFlowStep = .lookBack
    let unfinished: [UUID]
    private(set) var decisions: [UUID: WeeklyReviewTaskDisposition] = [:]
    private(set) var exceptions = Set<UUID>()
    /// Typed once, here. The saved review and the planned week both hold it.
    var focus = ""
    private(set) var moved = 0
    private(set) var placed = 0

    init(
        unfinished: [UUID],
        decisions: [UUID: WeeklyReviewTaskDisposition] = [:],
        exceptions: Set<UUID> = [],
        focus: String = ""
    ) {
        self.unfinished = unfinished
        let known = Set(unfinished)
        self.exceptions = exceptions.intersection(known)
        self.decisions = decisions.filter { known.contains($0.key) && !exceptions.contains($0.key) }
        self.focus = focus
    }

    /// An event that makes no sense on the current step changes nothing, so a
    /// double tap cannot save twice.
    mutating func handle(_ event: Event) {
        switch (step, event) {
        case (.lookBack, .next): step = .sort
        case (.sort, .back): step = .lookBack
        case (.sort, .allToNextWeek):
            handle(.bulk(.carry, excluding: []))
        case (.sort, .bulk(let disposition, let excluded)):
            exceptions = excluded.intersection(unfinished)
            for id in unfinished { decisions[id] = exceptions.contains(id) ? nil : disposition }
        case (.sort, .choose(let id, let disposition)) where unfinished.contains(id):
            exceptions.remove(id)
            decisions[id] = disposition
        case (.sort, .commit): step = .commit
        case (.commit, .saved(let count)):
            moved = count
            step = .plan
        case (.commit, .couldNotSave): step = .sort
        case (.plan, .reviewUndone):
            moved = 0
            step = .sort
        case (.plan, .finish(let count)):
            placed = count
            step = .done
        default: break
        }
    }

    /// A task left alone stays where it is.
    var toMove: Int { decisions.count }

    var commitTitle: String {
        switch toMove {
        case 0: String(localized: "Finish review")
        case 1: String(localized: "Move 1 task")
        default: String(localized: "Move \(toMove) tasks")
        }
    }

    var reviewReceipt: String {
        if exceptions.count == 1 { return String(localized: "\(moved) moved · 1 needs a choice") }
        if exceptions.count > 1 { return String(localized: "\(moved) moved · \(exceptions.count) need a choice") }
        return moved == 0 ? String(localized: "Week reviewed") : String(localized: "Week reviewed · \(moved) moved")
    }

    var planReceipt: String { Self.planReceipt(placed: placed) }

    static func planReceipt(placed: Int) -> String {
        placed == 0 ? String(localized: "Week planned") : String(localized: "Week planned · \(placed) placed")
    }
}

/// The changes a sorted week makes, as one batch under one receipt. Every task
/// goes through `TaskMoveRule`, so deadlines, times and the move count change
/// exactly as in the Move sheet.
enum WeeklySortMoves {
    struct Change: Equatable, Sendable {
        let taskIDs: [UUID]
        let mutations: [PlanMutation]
    }

    static func change(
        for tasks: [MovableTask],
        decisions: [UUID: WeeklyReviewTaskDisposition],
        nextWeek: Date,
        rule: TaskMoveRule
    ) -> Change {
        var ids: [UUID] = []
        var mutations: [PlanMutation] = []
        for task in tasks where task.isComplete == false {
            guard let disposition = decisions[task.id] else { continue }
            let made = switch disposition {
            case .carry: rule.mutations(moving: task, to: .day(nextWeek))
            // Off its day and still on the list. There is no "Later" place.
            case .later: rule.mutations(performing: .unschedule, on: task)
            case .drop: rule.mutations(moving: task, to: .someday)
            }
            guard made.isEmpty == false else { continue }
            ids.append(task.id)
            // Bulk preview leaves third moves untouched. A decision here for
            // one of those tasks is the person's individual choice.
            mutations += ThirdMove.asks(moveCount: task.state.moveCount)
                ? ThirdMove.startingOver(made, for: task, now: rule.now)
                : made
        }
        return Change(taskIDs: ids, mutations: mutations)
    }
}

/// The week's focus inside a saved review.
///
/// Alone it is the text itself. With a smallest version or protected time it
/// sits in one note behind labels, the format older reviews are stored in.
enum WeeklyFocusNote {
    private static let focusLabel = "Intention: "
    private static let smallestLabel = "Minimum viable week: "
    private static let protectedLabel = "Protected: "
    private static let otherLabels = [smallestLabel, protectedLabel]

    /// What a review stores: the focus alone, or all three answers behind the
    /// labels older versions already read.
    static func note(focus: String?, smallest: String?, protected: String?) -> String? {
        let focus = focus.flatMap(text), smallest = smallest.flatMap(text), protected = protected.flatMap(text)
        guard smallest != nil || protected != nil else { return focus }
        return [
            focus.map { focusLabel + $0 }, smallest.map { smallestLabel + $0 }, protected.map { protectedLabel + $0 }
        ].compactMap { $0 }.joined(separator: "\n")
    }

    static func smallest(in note: String?) -> String? { answer(after: smallestLabel, in: note) }
    static func protected(in note: String?) -> String? { answer(after: protectedLabel, in: note) }

    static func focus(in note: String?) -> String? {
        let lines = (note ?? "").components(separatedBy: .newlines)
        let isLabelled = lines.contains { line in ([focusLabel] + otherLabels).contains { line.hasPrefix($0) } }
        return isLabelled ? answer(after: focusLabel, in: note) : text(lines)
    }

    /// An answer can run over several lines; the next label ends it.
    private static func answer(after label: String, in note: String?) -> String? {
        let lines = (note ?? "").components(separatedBy: .newlines)
        guard let start = lines.firstIndex(where: { $0.hasPrefix(label) }) else { return nil }
        let rest = lines[(start + 1)...].prefix { line in otherLabels.allSatisfy { line.hasPrefix($0) == false } }
        return text([String(lines[start].dropFirst(label.count))] + rest)
    }

    static func text(_ value: String) -> String? { text([value]) }

    private static func text(_ lines: [String]) -> String? {
        let joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }
}

/// What a receipt in the workspace takes back.
enum WeeklyWorkspaceUndoToken: Equatable, Sendable {
    case planMutation
    case meeting(WeeklyMeetingDecisionReceipt)
    /// The review that led here: its moves and the review itself.
    case review
}

/// The planning receipts of one sitting, so "Undo" at the end puts all of them
/// back, newest first.
struct WeeklyPlacementLog: Equatable, Sendable {
    private struct Entry: Equatable, Sendable {
        let receiptID: UUID
        let placed: Int
    }

    private var entries: [Entry] = []

    var placed: Int { entries.reduce(0) { $0 + $1.placed } }
    var isEmpty: Bool { entries.isEmpty }
    var undoOrder: [UUID] { entries.reversed().map(\.receiptID) }

    mutating func record(_ receiptID: UUID?, placed: Int = 0) {
        guard let receiptID, entries.contains(where: { $0.receiptID == receiptID }) == false else { return }
        entries.append(Entry(receiptID: receiptID, placed: max(0, placed)))
    }

    mutating func remove(_ receiptID: UUID?) {
        entries.removeAll { $0.receiptID == receiptID }
    }
}
