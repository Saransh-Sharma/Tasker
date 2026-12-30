import Foundation
import LifeBoardContracts
import LifeBoardDomain

extension BriefingSource {
    /// Read the same selected sources for the timeline, conflicts and spoken
    /// detail. Never accept the calendar repository's fallback to all calendars.
    func readDay(tasks: [PlanningTaskSummary], now: Date) async throws -> BriefingDay {
        guard let bounds = calendar.dateInterval(of: .day, for: now) else { throw Unreadable() }
        let selected = Set(WorkspacePreferencesStore.shared.load().selectedCalendarIDs)
        var context = PlanningCalendarContext(authorization: .notDetermined)
        var status: BriefingCalendarStatus = .noneSelected
        if !selected.isEmpty {
            do {
                context = try await planning.fetchCommitments(from: bounds.start, to: bounds.end)
                context.commitments.removeAll { !selected.contains($0.calendarID) }
                switch context.authorization {
                case .authorized: status = .available
                case .unavailable: status = .failed
                case .notDetermined, .restricted, .denied: status = .denied
                }
            } catch {
                status = .failed
            }
        }
        let profiles = try? await planning.fetchWorkingHoursProfiles()
        let blocks = try? await planning.fetchTimeBlocks(from: bounds.start, to: bounds.end)
        let profile = profiles?.first(where: \.isDefault) ?? profiles?.first
        let inputs = PlanDayProjectionInputs(
            tasks: tasks, allBlocks: blocks ?? [], workingProfile: profile, calendarContext: context,
            calendarState: .fresh(fetchedAt: context.fetchedAt), calendar: calendar, now: now
        )
        let day = PlanningDay(date: now, timeZone: calendar.timeZone, calendar: calendar)
        let snapshot = inputs.snapshot(for: day)
        var hours = blocks == nil ? [] : snapshot.workingIntervals
        #if DEBUG && targetEnvironment(simulator)
        let flags = ProcessInfo.processInfo.arguments
        if flags.contains("-UI_TESTING"), flags.contains("-DISABLE_CLOUD_SYNC"),
           flags.contains(where: { $0.hasPrefix("-LIFEBOARD_REVIEW=") }) {
            let base = min(max(8, calendar.component(.hour, from: now)), 20)
            func minute(_ offset: Int) -> Date {
                calendar.date(byAdding: .minute, value: base * 60 + offset, to: bounds.start) ?? bounds.start
            }
            let samples: [(String, Int, Int)] = [
                ("Design review", 20, 50), ("Project sync", 65, 125), ("Team check-in", 80, 110),
                ("Focus time", 135, 165), ("Dentist", 180, 215)
            ]
            context.commitments = samples.enumerated().map { i, item in
                CalendarCommitment(
                    id: "review-\(i)", calendarID: "review", title: item.0,
                    startAt: minute(item.1), endAt: minute(item.2), availability: "0"
                )
            }
            status = .available
            hours = [DateInterval(start: minute(0), end: min(bounds.end, minute(540)))]
        }
        #endif
        var result = BriefingDay(
            tasks: tasks, events: context.commitments, blocks: snapshot.blocks, working: hours,
            status: status, now: now, calendar: calendar
        )
        if profiles == nil { result.unavailable.append(String(localized: "Working hours")) }
        if blocks == nil { result.unavailable.append(String(localized: "Time blocks")) }
        return result
    }

    @MainActor
    func paper(
        kind: BriefingKind, now: Date, store: DayCloseStore?, allowsWriting: Bool
    ) async throws -> BriefingPaper {
        var labels = BriefingLabels(calendar: calendar, reference: now)
        switch kind {
        case .morning, .night:
            let tasks = try await planning.fetchOpenPlanningTasks()
            let projects = (try? await planning.fetchPlanningProjects()) ?? []
            labels.projects = Dictionary(projects.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            let day = store?.day.startDate(calendar: calendar) ?? BriefingReturn.reference(kind, at: now, calendar: calendar)
            labels = BriefingLabels(calendar: calendar, reference: day, projects: labels.projects)
            var result: BriefingPaper
            if kind == .morning {
                let asOf = calendar.isDate(day, inSameDayAs: now) ? now : day
                result = BriefingBuilder.morningPaper(try await readDay(tasks: tasks, now: asOf), labels: labels)
            } else {
                let close = store ?? closeStore(PlanningDay(date: day, timeZone: calendar.timeZone, calendar: calendar))
                if store == nil { await close.load() }
                if case .failed = close.loadState { throw Unreadable() }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { throw Unreadable() }
                let saved = BriefingSavedNight(store: close)
                let applied = close.alreadyClosed ? close.appliedReceipt : nil
                let otherIDs = (applied?.completedTaskIDs ?? []).subtracting(saved.finished.map(\.id))
                var extraFinished: [BriefingPaper.Row] = []
                for id in otherIDs {
                    guard let name = try? await planning.focusTaskTitle(taskID: id) else { continue }
                    extraFinished.append(.init(id: "finished.\(id.uuidString)", title: name, route: .taskDetail(id)))
                }
                result = BriefingBuilder.nightPaper(
                    saved, focusMinutes: close.ribbon?.summary.focusedMinutes,
                    tomorrow: try await readDay(tasks: tasks, now: next), labels: labels,
                    movedTasks: tasks.filter { saved.moved.contains($0.id) }, extraFinished: extraFinished,
                    focus: close.ribbon?.segments.filter { $0.kind == .focused } ?? []
                )
            }
            try Task.checkCancellation()
            await addTracking(to: &result, labels: labels, allowsWriting: allowsWriting)
            return result
        case .now: return try await nowPaper(now: now, labels: labels)
        case .week: return try await reviewPaper(now: now)
        case .catchUp: return try await returnPaper(now: now, labels: labels)
        }
    }

    private func nowPaper(now: Date, labels: BriefingLabels) async throws -> BriefingPaper {
        let labels = await withProjects(labels)
        let input = try await current(now: now)
        let briefing = BriefingBuilder.now(input, calendar: calendar)
        var result = BriefingBuilder.shortPaper(briefing, labels: labels)
        if input.calendarFailed { result.unavailable.append(String(localized: "Calendar")) }
        let other = BriefingBuilder.laterToday(input, briefing: briefing, labels: labels)
        guard !result.groups.isEmpty else { result.groups = other; return result }
        for (i, line) in briefing.lines.enumerated() {
            switch line.content {
            case .now(let name, _) where name.kind == .task:
                if case .task(let item) = input.choice, let task = input.ready.first(where: { $0.id == item.id }) {
                    let info = labels.task(task, for: .plan)
                    result.groups[0].rows[i].details = info.details
                    result.groups[0].rows[i].subtitle = task.dueDate.map(labels.dueFact) ?? ""
                }
            case .tally where !input.held.isEmpty:
                result.groups[0].rows[i].children = input.held.map { labels.task($0, for: .plan) }
                result.groups[0].rows[i].route = nil
            case .now(let name, _) where name.kind == .event:
                if case .event(let event) = input.choice {
                    result.groups[0].rows[i].details = [labels.span(event.startAt, event.endAt)]
                    result.groups[0].rows[i].route = nil
                }
            case .next(let item, _) where item.name.kind == .event:
                result.groups[0].rows[i].route = nil
                result.groups[0].rows[i].details = input.events
                    .filter { $0.title == item.name.title && $0.startAt == item.startAt }
                    .map { labels.span($0.startAt, $0.endAt) }
            case .allDone:
                if let bounds = calendar.dateInterval(of: .day, for: now),
                   let finished = try? await completions.completions(on: bounds) {
                    result.groups[0].rows[i].children = finished.map {
                        .init(id: "done.\($0.id.uuidString)", title: $0.title, route: .taskDetail($0.id))
                    }
                }
            default: break
            }
        }
        result.groups.append(contentsOf: other)
        return result
    }

    private func withProjects(_ labels: BriefingLabels) async -> BriefingLabels {
        var labels = labels
        let projects = (try? await planning.fetchPlanningProjects()) ?? []
        labels.projects = Dictionary(projects.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return labels
    }

    private func reviewPaper(now: Date) async throws -> BriefingPaper {
        let weeks = WeeklyFlowWeeks.resolve(now: now, weekStartsOn: weekStartsOn(), calendar: calendar)
        let review = try await reviewPaper(weeks: weeks, now: now)
        guard review.isEmpty, weeks.planned.start <= now, now < weeks.planned.end else { return review }
        try Task.checkCancellation()
        let current = WeeklyFlowWeeks.planning(from: weeks.planned.end, calendar: calendar)
        return try await reviewPaper(weeks: current, now: now)
    }

    private func reviewPaper(weeks: WeeklyFlowWeeks, now: Date) async throws -> BriefingPaper {
        var facts = try await week.facts(for: weeks)
        // Weekly review's rescue list also includes work older than its range.
        facts.unfinished.removeAll { task in
            let day = PlanDayProjectionInputs.effectivePlanningDay(for: task, calendar: calendar)?
                .startDate(calendar: calendar) ?? task.dueDate
            return day.map { $0 < weeks.reviewed.start || $0 >= weeks.reviewed.end } ?? true
        }
        let goals = try? await weeklyGoals(weeks, now: now)
        let moves = try? await movedToNextWeek(weeks)
        let labels = await withProjects(BriefingLabels(calendar: calendar, reference: now))
        var result = BriefingBuilder.weekPaper(facts, weeks: weeks, goals: goals ?? [:], moves: moves ?? [], labels: labels)
        if goals == nil { result.unavailable.append(String(localized: "Habits")) }
        if moves == nil { result.unavailable.append(String(localized: "Moves")) }
        return result
    }

    private func returnPaper(now: Date, labels: BriefingLabels) async throws -> BriefingPaper {
        let tasks = try await planning.fetchOpenPlanningTasks()
        let labels = await withProjects(labels)
        let streaks = try? await activeStreaks(now: now)
        let input = CatchUpBriefingInput(
            tasks: tasks, streaks: streaks ?? [], daysAway: daysAway() ?? BriefingReturn.days(now: now, calendar: calendar),
            now: now, calendar: calendar
        )
        let briefing = BriefingBuilder.catchUp(input, calendar: calendar)
        var result = BriefingBuilder.shortPaper(briefing, labels: labels)
        if streaks == nil { result.unavailable.append(String(localized: "Habits")) }
        guard !result.groups.isEmpty else { return result }
        var groups: [BriefingPaper.Group] = []
        var overview: [BriefingPaper.Row] = []
        for (index, line) in briefing.lines.enumerated() {
            let row = result.groups[0].rows[index]
            switch line.content {
            case .waiting:
                let older = WelcomeBackPolicy.olderTasks(in: tasks, now: now, calendar: calendar)
                groups.append(.preview(
                    .earlier, title: row.title, fact: row.trailing, summary: row.speech,
                    rows: older.map { labels.task($0, for: .earlier) }
                ))
            case .today:
                let today = TodaysOpenTasks.all(in: tasks, on: now, calendar: calendar)
                groups.append(.preview(
                    .work, title: row.title, fact: row.trailing, summary: row.speech,
                    rows: TodaysOpenTasks.mustDoFirst(today).map { labels.task($0, for: .plan) }
                ))
            default: overview.append(row)
            }
        }
        if !overview.isEmpty { groups.insert(.init(id: .catchUp, rows: overview), at: 0) }
        result.groups = groups
        return result
    }
}
