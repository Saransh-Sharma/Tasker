import Foundation
import LifeBoardDomain
import LifeBoardUI

/// The readable card has no line limit. The six spoken highlights reference
/// stable row IDs, so a selection or a highlight never shifts to another fact.
struct BriefingPaper: Equatable, Sendable {
    enum Section: String, Sendable {
        case work, upcoming
        case plan, deadlines, habits, writing, energy, earlier, recap, open, tomorrow, now, week, catchUp
    }

    struct Group: Identifiable, Equatable, Sendable {
        let id: Section
        var title = ""
        var fact = ""
        var summary: BriefingPhrase?
        var rows: [Row] = []
        /// Replaces only the preview; hidden rows never push other sections out.
        var all: [Row]?
        var headingID: String { "heading.\(id.rawValue)" }
    }

    struct Row: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        var subtitle = ""
        var trailing = ""
        var details: [String] = []
        var route: AppRoute?
        var speech: BriefingPhrase?
        var emphasis = false
        var marks: [HabitDayMarkKind] = []
        var progress: Double?
        var deadline: Deadline?
        var decision: UUID?
        var children: [Row] = []

        var expands: Bool {
            !details.isEmpty || route != nil || deadline != nil || decision != nil || !children.isEmpty
        }
    }

    struct Deadline: Equatable, Sendable {
        let id: UUID
        let due: Date
    }

    let kind: BriefingKind
    let date: Date
    var groups: [Group] = []
    var unavailable: [String] = []
    var timeline: BriefingDay?
    var end: Date?

    var isEmpty: Bool { groups.isEmpty && unavailable.isEmpty && timeline == nil }

    func sentences(names: Bool, from id: String? = nil) -> [BriefingUtterance] {
        var lines: [BriefingUtterance] = []
        var reached = id == nil
        func append(_ phrase: BriefingPhrase?, at key: String) {
            if key == id { reached = true }
            guard reached, let phrase else { return }
            let text = phrase.text(names: names)
            guard !text.isEmpty else { return }
            lines.append(BriefingUtterance(id: key, text: text))
        }
        for group in groups {
            append(group.summary, at: group.headingID)
            let rows = group.all?.contains(where: { $0.id == id }) == true ? (group.all ?? []) : group.rows
            for row in rows {
                if row.id == id {
                    append(row.speech, at: row.id)
                } else if group.id == .open {
                    // The saved tally already names the unfinished count.
                    if names || !row.trailing.isEmpty { append(row.speech, at: row.id) }
                } else if group.summary == nil || group.id == .plan || group.id == .recap {
                    append(row.speech, at: row.id)
                }
            }
        }
        return Array(lines.prefix(Briefing.mostLines))
    }
}

struct BriefingUtterance: Equatable, Sendable, Identifiable {
    let id: String
    let text: String
}

/// Both forms are made from the same row. Plain strings are restricted to
/// app-generated facts. Personal titles always pass through a separate field.
struct BriefingPhrase: Equatable, Sendable {
    let quiet: String
    let named: String?

    init(_ quiet: String, named: String? = nil) {
        self.quiet = quiet
        self.named = named
    }

    init(name: BriefingName, fact: String, prefix: String = "") {
        let title = SpokenTitle.text(name.title)
        let intro = prefix.isEmpty ? "" : prefix + ", "
        let detail = fact.isEmpty ? "" : ", " + fact
        self.init(intro + name.quiet + detail, named: title.isEmpty ? nil : intro + title + detail)
    }

    func text(names: Bool) -> String {
        let value = names ? (named ?? quiet) : quiet
        return value.replacingOccurrences(of: RowFact.separator, with: ", ")
    }
}

enum BriefingTracking: String, CaseIterable, Sendable {
    case habits, writing, energy

    enum Choice: String, CaseIterable, Sendable {
        case automatic, pin, hide

        var title: String {
            switch self {
            case .automatic: String(localized: "Automatic")
            case .pin: String(localized: "Pin")
            case .hide: String(localized: "Hide")
            }
        }
    }

    var title: String {
        switch self {
        case .habits: String(localized: "Habits")
        case .writing: String(localized: "Journal")
        case .energy: String(localized: "Calories")
        }
    }

    var storageKey: String { "lifeboardBriefingSection\(rawValue)V1" }

    func choice(defaults: UserDefaults = .standard) -> Choice {
        Choice(rawValue: defaults.string(forKey: storageKey) ?? "") ?? .automatic
    }
}

enum BriefingHabit {
    /// Missing dates occupy columns but never count as skipped days.
    static func week(_ marks: [HabitDayMarkKind]) -> [HabitDayMarkKind] {
        Array(repeating: .notStarted, count: max(0, 7 - marks.count)) + Array(marks.suffix(7))
    }

    static func tally(done: Int, due: Int) -> String {
        due == 1 ? String(localized: "\(done) of 1 day") : String(localized: "\(done) of \(due) days")
    }

    /// The board counts a cover as due but not done. Weekly goals count only
    /// dates since creation, and monthly goals have no weekly denominator.
    static func eligible(_ marks: [HabitDayMarkKind], goal: HabitPeriodGoal?) -> Int? {
        let days = marks.filter { $0 != .future && $0 != .notStarted }
        guard !days.isEmpty else { return nil }
        if let goal { return goal.period == .week ? min(goal.count, days.count) : nil }
        let due = days.count { $0 != .dayOff }
        return due > 0 ? due : nil
    }
}

/// Local-day formatting always uses the same calendar as the read, including
/// tomorrow's dates in an after-midnight close.
struct BriefingLabels: Sendable {
    let calendar: Calendar
    let reference: Date
    var projects: [UUID: String] = [:]

    var style: Date.FormatStyle {
        Date.FormatStyle(locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone)
    }

    func date(_ value: Date) -> String {
        value.formatted(style.weekday(.abbreviated).month(.abbreviated).day())
    }

    func time(_ value: Date) -> String {
        value.formatted(Date.FormatStyle(
            date: .omitted, time: .shortened,
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ))
    }

    func span(_ start: Date, _ end: Date) -> String {
        if calendar.isDate(start, inSameDayAs: end) { return "\(time(start)) – \(time(end))" }
        return "\(date(start)), \(time(start)) – \(date(end)), \(time(end))"
    }

    func due(_ value: Date, relative: Bool = true) -> String {
        let day = relative && calendar.isDate(value, inSameDayAs: reference) ? String(localized: "Today") : date(value)
        if TaskScheduleNormalizer.isDateOnly(value, calendar: calendar) { return day }
        return String(localized: "\(day), \(time(value))")
    }

    func dueFact(_ value: Date) -> String {
        if calendar.isDate(value, inSameDayAs: reference) {
            return TaskScheduleNormalizer.isDateOnly(value, calendar: calendar)
                ? String(localized: "Due today") : String(localized: "Due today, \(time(value))")
        }
        return String(localized: "Due \(due(value))")
    }

    func count(_ number: Int) -> String {
        number == 1 ? String(localized: "1 task") : String(localized: "\(number) tasks")
    }

    func duration(_ seconds: TimeInterval) -> String {
        LifeBoardDuration.text(minutes: max(1, Int((seconds / 60).rounded(.up))))
    }

    func event(_ value: CalendarCommitment, prefix: String = "") -> BriefingPaper.Row {
        let range = span(value.startAt, value.endAt)
        let name = BriefingName(kind: .event, title: value.title)
        return BriefingPaper.Row(
            id: "event.\(value.occurrenceKey(calendar: calendar, timeZone: calendar.timeZone))",
            title: value.title, subtitle: duration(value.duration), trailing: time(value.startAt),
            details: [range], speech: BriefingPhrase(name: name, fact: time(value.startAt), prefix: prefix)
        )
    }

    enum Purpose: String { case plan, deadline, earlier, open, outlook, dueTomorrow, shortfall }

    func task(_ task: PlanningTaskSummary, for purpose: Purpose, unplanned: Bool = false) -> BriefingPaper.Row {
        let start = task.scheduledStartAt.flatMap { TaskScheduleNormalizer.isDateOnly($0, calendar: calendar) ? nil : $0 }
        let estimate = task.estimatedDuration.flatMap { $0 > 0 ? duration($0) : nil }
        let project = task.projectID.flatMap { projects[$0] }
        let facts = [project, estimate].compactMap { $0 }.joined(separator: RowFact.separator)
        var row = BriefingPaper.Row(
            id: "\(purpose.rawValue).\(task.id.uuidString)", title: task.title, subtitle: facts,
            trailing: start.map(time) ?? "", route: .taskDetail(task.id)
        )
        if let start {
            let end = task.scheduledEndAt ?? task.estimatedDuration.map { start.addingTimeInterval($0) }
            row.details.append(end.map { span(start, $0) } ?? time(start))
        }
        if let date = task.dueDate {
            row.details.append(String(localized: "Due \(due(date, relative: false))"))
        }
        switch purpose {
        case .deadline:
            row.subtitle = unplanned ? "" : String(localized: "Planned today")
            row.trailing = task.dueDate.map { due($0) } ?? ""
            if !facts.isEmpty { row.details.append(facts) }
            if unplanned, let due = task.dueDate { row.deadline = .init(id: task.id, due: due) }
        case .earlier:
            if let day = PlanDayProjectionInputs.effectivePlanningDay(for: task, calendar: calendar)?
                .startDate(calendar: calendar) ?? task.dueDate {
                row.trailing = date(day)
                row.details.append(String(localized: "Planned \(date(day))"))
            }
        case .open, .dueTomorrow, .shortfall:
            row.trailing = task.dueDate.map(dueFact) ?? ""
            if purpose == .open { row.decision = task.id }
        case .plan, .outlook: break
        }
        let name = BriefingName(kind: .task, title: task.title)
        let fact = purpose == .deadline ? task.dueDate.map(dueFact) ?? "" : row.trailing
        row.speech = BriefingPhrase(name: name, fact: fact, prefix: purpose == .outlook ? String(localized: "Tomorrow") : "")
        return row
    }

    func detail(_ item: BriefingDay.Detail, tomorrow: Bool = false) -> BriefingPaper.Row {
        let prefix = tomorrow ? String(localized: "Tomorrow") : ""
        switch item {
        case .task(let work):
            return task(work, for: tomorrow ? .outlook : .plan)
        case .event(let meeting): return event(meeting, prefix: prefix)
        case .block(let block):
            let name = BriefingName(kind: .task, title: block.title)
            return .init(
                id: "block.\(block.id.uuidString)", title: block.title, subtitle: String(localized: "Time block"),
                trailing: time(block.startAt), details: [span(block.startAt, block.endAt)],
                route: block.taskID.map(AppRoute.taskDetail),
                speech: .init(name: name, fact: time(block.startAt), prefix: prefix)
            )
        case let .overlap(events, start, end):
            let length = duration(end.timeIntervalSince(start))
            let title = events.count > 2 ? String(localized: "\(events.count) events overlap") : String(localized: "Events overlap")
            let phrase = String(localized: "\(title) at \(time(start)) for \(length)")
            return .init(
                id: "overlap.\(start.timeIntervalSinceReferenceDate)", title: title, subtitle: length,
                trailing: time(start), details: events.map { "\($0.title) · \(span($0.startAt, $0.endAt))" },
                speech: .init(tomorrow ? String(localized: "Tomorrow, \(phrase)") : phrase), emphasis: true
            )
        case let .shortfall(work, seconds):
            var row = task(work, for: .shortfall)
            row.subtitle = String(localized: "\(duration(seconds)) short")
            row.emphasis = true
            row.speech = .init(name: .init(kind: .task, title: work.title), fact: "\(row.subtitle), \(row.trailing)", prefix: prefix)
            return row
        case .overrun(let seconds):
            let text = String(localized: "\(duration(seconds)) over")
            return .init(id: "overrun", title: text, route: .planDay, speech: .init(text), emphasis: true)
        }
    }
}
