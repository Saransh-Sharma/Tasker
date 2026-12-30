import Foundation
import LifeBoardContracts
import LifeBoardDomain
import LifeBoardUI

extension BriefingBuilder {
    static func morningPaper(_ day: BriefingDay, labels: BriefingLabels) -> BriefingPaper {
        var paper = BriefingPaper(kind: .morning, date: day.now)
        paper.unavailable = day.unavailable
        if day.status == .failed { paper.unavailable.append(String(localized: "Calendar")) }
        if day.showsTimeline { paper.timeline = day }
        let preview = day.details.map { labels.detail($0) }
        if !day.planned.isEmpty || !preview.isEmpty {
            let size = labels.count(day.planned.count)
            let title = day.planned.isEmpty ? "" : size
            let duration = MorningBriefLine.text(
                plannedCount: 0, estimate: day.estimate ?? 0, firstAt: nil, calendar: labels.calendar
            ) ?? ""
            let spokenDuration = day.estimate.map(labels.duration) ?? ""
            let summary = [title, spokenDuration].filter { !$0.isEmpty }.joined(separator: RowFact.separator)
            let all = day.planned.map { labels.task($0, for: .plan) }
            paper.groups.append(.init(
                id: .plan, title: title, fact: duration, summary: title.isEmpty ? nil : .init(summary),
                rows: preview, all: all.isEmpty ? nil : all
            ))
        }
        if !day.deadlines.isEmpty {
            let due = String(localized: "\(day.deadlines.count) due")
            let ids = Set(day.planned.map(\.id))
            let rows = day.deadlines.map { work in
                var row = labels.task(work, for: .deadline, unplanned: day.unplanned.contains(work.id))
                if !ids.contains(work.id), row.deadline == nil { row.subtitle = "" }
                return row
            }
            paper.groups.append(.init(
                id: .deadlines, title: String(localized: "Deadlines"), fact: due,
                summary: .init(String(localized: "Deadlines, \(due)")), rows: Array(rows.prefix(3)),
                all: rows.count > 3 ? rows : nil
            ))
        }
        if !day.earlier.isEmpty {
            let count = labels.count(day.earlier.count)
            paper.groups.append(.init(
                id: .earlier, title: String(localized: "From earlier"), fact: count,
                summary: .init(String(localized: "\(count) from earlier")),
                rows: day.earlier.map { labels.task($0, for: .earlier) }
            ))
        }
        return paper
    }

    static func nightPaper(
        _ saved: BriefingSavedNight, focusMinutes: Int?, tomorrow: BriefingDay, labels: BriefingLabels,
        movedTasks: [PlanningTaskSummary], extraFinished: [BriefingPaper.Row], focus: [DayCloseRibbonSegment]
    ) -> BriefingPaper {
        var paper = BriefingPaper(kind: .night, date: labels.reference)
        let tally = DayCloseHeader.text(
            done: saved.tasks.done, left: saved.tasks.left, focusMinutes: nil, habits: nil
        )
        var recap = BriefingPaper.Group(id: .recap, title: tally ?? "", summary: tally.map { .init($0) })
        if saved.tasks.done == nil { paper.unavailable.append(String(localized: "Finished tasks")) }
        paper.unavailable += tomorrow.unavailable
        if tomorrow.status == .failed { paper.unavailable.append(String(localized: "Calendar")) }
        var finished = saved.finished.map {
            BriefingPaper.Row(
                id: "finished.\($0.id.uuidString)", title: $0.title,
                trailing: labels.time($0.completedAt), route: .taskDetail($0.id)
            )
        }
        finished.append(contentsOf: extraFinished)
        if let focusMinutes, focusMinutes > 0 {
            let fact = labels.duration(Double(focusMinutes) * 60)
            let sessions = focus.filter { $0.kind == .focused }.map { session in
                let id = UUID(uuidString: String(session.id.dropFirst("focus.".count)))
                return BriefingPaper.Row(
                    id: session.id, title: labels.span(session.startAt, session.endAt),
                    route: id.map { .focusSession($0) }
                )
            }
            recap.rows.append(.init(
                id: "focus", title: String(localized: "Focus"), trailing: fact,
                route: .focusHistory, speech: .init(String(localized: "\(fact) of focus")), children: sessions
            ))
        }
        if saved.tasks.moved > 0 {
            let listed = Set(tomorrow.planned.map(\.id))
            let every = saved.moved.isSubset(of: listed)
            let moved = every ? String(localized: "\(saved.tasks.moved) to Tomorrow") : "\(saved.tasks.moved)"
            recap.rows.append(.init(
                id: "moved", title: String(localized: "Moved"), trailing: moved,
                speech: .init(String(localized: "Moved, \(moved)")),
                children: movedTasks.map { labels.task($0, for: .outlook) }
            ))
        }
        if !finished.isEmpty { recap.all = finished + recap.rows }
        if tally != nil || !recap.rows.isEmpty { paper.groups.append(recap) }
        if !saved.open.isEmpty {
            let rows = saved.open.map { labels.task($0, for: .open) }
            paper.groups.append(.init(
                id: .open, title: String(localized: "Still open"),
                rows: Array(rows.prefix(2)), all: rows.count > 2 ? rows : nil
            ))
        }
        var outlook: [BriefingPaper.Row] = []
        var shown = Set(saved.open.map(\.id))
        if let detail = tomorrow.details.first {
            switch detail {
            case .overlap, .shortfall:
                outlook.append(labels.detail(detail, tomorrow: true))
                if let id = detail.taskID { shown.insert(id) }
            default: break
            }
        }
        if let next = tomorrow.commitments.first(where: { !shown.containsOptional($0.taskID) }) {
            outlook.append(labels.detail(next, tomorrow: true))
            if let id = next.taskID { shown.insert(id) }
        }
        for task in tomorrow.deadlines where !shown.contains(task.id) {
            guard let due = task.dueDate, labels.calendar.isDate(due, inSameDayAs: tomorrow.now) else { continue }
            outlook.append(labels.task(task, for: .dueTomorrow))
            break
        }
        if !outlook.isEmpty {
            paper.groups.append(.init(
                id: .tomorrow, title: String(localized: "Tomorrow"), fact: labels.date(tomorrow.now), rows: outlook
            ))
        }
        return paper
    }

    /// Use the existing localized short lines for Now and Catch-up. The same
    /// structured facts supply both the title-free and the opt-in named forms.
    static func shortPaper(_ briefing: Briefing, labels: BriefingLabels) -> BriefingPaper {
        var paper = BriefingPaper(kind: briefing.kind, date: briefing.date)
        let calendar = labels.calendar
        let spoken = SpokenText(calendar: calendar, timeZone: calendar.timeZone, saysNames: true)
        var privateWords = spoken
        privateWords.saysNames = false
        let named = spoken.sentences(for: briefing)
        let quiet = privateWords.sentences(for: briefing)
        var rows: [BriefingPaper.Row] = []
        for (index, line) in briefing.lines.enumerated() where line.content != .nothingPlanned {
            let phrase = BriefingPhrase(
                quiet.filter { $0.lineIndex == index }.map(\.text).joined(separator: " "),
                named: named.filter { $0.lineIndex == index }.map(\.text).joined(separator: " ")
            )
            rows.append(.init(
                id: "\(briefing.kind.rawValue).\(index)", title: line.label,
                trailing: line.facts.joined(separator: RowFact.separator),
                route: line.opens?.route, speech: phrase
            ))
        }
        if !rows.isEmpty { paper.groups = [.init(id: briefing.kind == .now ? .now : .catchUp, rows: rows)] }
        return paper
    }

    /// Keep the current choice and next commitment at the top, then list
    /// only other known records. Preserve each occurrence's own time range.
    static func laterToday(
        _ input: NowBriefingInput, briefing: Briefing, labels: BriefingLabels
    ) -> [BriefingPaper.Group] {
        var tasks = input.ready
        var events = input.events.filter {
            $0.startAt > input.now && $0.endAt > $0.startAt &&
                $0.endAt.timeIntervalSince($0.startAt) <= HomeHeroCommitmentPolicy.longestCommitment
        }
        for line in briefing.lines {
            if case .taskDetail(let id) = line.opens?.route { tasks.removeAll { $0.id == id } }
            if case .next(let item, _) = line.content, item.name.kind == .event,
               let index = events.firstIndex(where: { $0.startAt == item.startAt && $0.title == item.name.title }) {
                events.remove(at: index)
            }
        }
        switch input.choice {
        case .focusRunning(let focus), .focusEnded(let focus):
            tasks.removeAll { $0.id == focus.taskID }
        default: break
        }
        var groups: [BriefingPaper.Group] = []
        if !events.isEmpty {
            events.sort { $0.startAt == $1.startAt ? $0.id < $1.id : $0.startAt < $1.startAt }
            let rows = events.map { event in
                let time = labels.time(event.startAt)
                let span = labels.span(event.startAt, event.endAt)
                return BriefingPaper.Row(
                    id: "scheduled.\(event.id).\(event.startAt.timeIntervalSince1970)", title: event.title,
                    subtitle: labels.duration(event.endAt.timeIntervalSince(event.startAt)), trailing: time,
                    details: [span], speech: .init(name: .init(kind: .event, title: event.title), fact: time)
                )
            }
            groups.append(.preview(.upcoming, title: String(localized: "Later today"), rows: rows))
        }
        if !tasks.isEmpty {
            let count = labels.count(tasks.count)
            groups.append(.preview(
                .work, title: String(localized: "Other tasks"), fact: count,
                summary: .init(String(localized: "Other tasks, \(count)")),
                rows: tasks.map { labels.task($0, for: .plan) }
            ))
        }
        return groups
    }

    static func weekPaper(
        _ facts: WeeklyReviewFacts, weeks: WeeklyFlowWeeks, goals: [UUID: Int?], moves: [PlanningTaskSummary],
        labels: BriefingLabels
    ) -> BriefingPaper {
        let calendar = labels.calendar
        let lines = WeeklyReflectionLines.lines(for: facts.records, calendar: calendar)
        var paper = BriefingPaper(kind: .week, date: weeks.reviewed.start)
        paper.end = calendar.date(byAdding: .day, value: -1, to: weeks.reviewed.end)
        var rows: [BriefingPaper.Row] = []
        if let done = lines.first(where: { $0.kind == .finished }), !done.records.isEmpty {
            let detail = done.records.enumerated().map { index, record in
                BriefingPaper.Row(
                    id: "finished.\(index).\(record.id.uuidString)", title: record.title,
                    trailing: record.detail ?? "", route: record.taskID.map(AppRoute.taskDetail)
                )
            }
            rows.append(.init(
                id: "done", title: String(localized: "Finished"), trailing: done.fact,
                speech: .init(String(localized: "\(done.fact) done")), children: detail
            ))
        }
        if let focus = lines.first(where: { $0.kind == .focus }), !focus.records.isEmpty {
            let records = focus.records.map {
                BriefingPaper.Row(
                    id: "focus.\($0.id.uuidString)", title: $0.title, trailing: $0.detail ?? "",
                    route: .focusSession($0.id)
                )
            }
            rows.append(.init(
                id: "focus", title: String(localized: "Focus"), trailing: focus.fact,
                speech: .init(String(localized: "\(focus.fact) of focus")), children: records
            ))
        }
        if !moves.isEmpty {
            rows.append(.init(
                id: "moved", title: String(localized: "Moved to next week"), trailing: "\(moves.count)",
                speech: .init(String(localized: "\(moves.count) moved to next week")),
                children: moves.map { labels.task($0, for: .outlook) }
            ))
        }
        if !rows.isEmpty { paper.groups.append(.init(id: .week, rows: rows)) }
        if !facts.unfinished.isEmpty {
            let open = labels.count(facts.unfinished.count)
            let tasks = facts.unfinished.map { task -> BriefingPaper.Row in
                var row = labels.task(task, for: .plan)
                if let date = PlanDayProjectionInputs.effectivePlanningDay(for: task, calendar: calendar)?
                    .startDate(calendar: calendar) ?? task.dueDate {
                    row.trailing = labels.date(date)
                }
                return row
            }
            paper.groups.append(.preview(
                .work, title: String(localized: "Still open"), fact: open,
                summary: .init(String(localized: "\(open) still open")), rows: tasks
            ))
        }
        let habitRows = facts.records.habits.compactMap { habit -> BriefingPaper.Row? in
            guard let goal = goals[habit.id], habit.daysDone > 0 else { return nil }
            let fact = goal.map { BriefingHabit.tally(done: min(habit.daysDone, $0), due: $0) }
                ?? (habit.daysDone == 1 ? String(localized: "1 day") : String(localized: "\(habit.daysDone) days"))
            return .init(
                id: "habit.\(habit.id.uuidString)", title: habit.title, trailing: fact, route: .habitDetail(habit.id),
                speech: .init(name: .init(kind: .habit, title: habit.title), fact: fact)
            )
        }
        if !habitRows.isEmpty {
            paper.groups.append(.init(id: .habits, title: String(localized: "Habits"), rows: habitRows))
        }
        return paper
    }
}

private extension Set where Element == UUID {
    func containsOptional(_ value: UUID?) -> Bool { value.map(contains) ?? false }
}

extension BriefingPaper.Group {
    static func preview(
        _ id: BriefingPaper.Section, title: String, fact: String = "",
        summary: BriefingPhrase? = nil, rows: [BriefingPaper.Row]
    ) -> Self {
        Self(id: id, title: title, fact: fact, summary: summary,
             rows: Array(rows.prefix(3)), all: rows.count > 3 ? rows : nil)
    }
}
