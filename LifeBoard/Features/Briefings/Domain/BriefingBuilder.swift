import Foundation
import LifeBoardContracts
import LifeBoardDomain

/// The five briefings. Each is a function of its input: nothing is read and
/// nothing is counted here. A part that is zero or unknown is left out.
enum BriefingBuilder {
    /// More habits than this and the week's line stops being one line.
    static let mostHabits = 3
    /// Beyond an hour the start time says it better.
    static let countdownMinutes = 60

    // MARK: Morning

    static func morning(_ input: MorningBriefingInput, calendar: Calendar = .current) -> Briefing {
        let size = parts(MorningBriefLine.text(
            plannedCount: input.plannedCount, estimate: input.estimate, firstAt: nil, calendar: calendar
        ))
        var lines: [BriefingLine] = []
        func add(_ content: BriefingContent, opens: ResolvedRecordRoute) {
            lines.append(BriefingLine(content, opens: opens, calendar: calendar))
        }

        if let first = input.agenda.first ?? input.lead { add(.first(first), opens: first.opens) }
        if let second = input.agenda.dropFirst().first { add(.then(second), opens: second.opens) }
        if input.habitCount > 0 {
            add(.habitsToday(input.habitCount, best: input.bestStreak), opens: BriefingDoor.habits)
        }
        if input.fromEarlier > 0 { add(.fromEarlier(input.fromEarlier), opens: BriefingDoor.backlog) }
        // A date alone says nothing.
        if size.isEmpty == false || lines.isEmpty == false {
            lines.insert(BriefingLine(.day(input.now, facts: size), opens: BriefingDoor.day, calendar: calendar), at: 0)
        }
        return Briefing(kind: .morning, date: input.now, lines: lines, calendar: calendar)
    }

    // MARK: Night

    static func night(_ input: NightBriefingInput, calendar: Calendar = .current) -> Briefing {
        var lines: [BriefingLine] = []
        func add(_ content: BriefingContent, opens: ResolvedRecordRoute) {
            lines.append(BriefingLine(content, opens: opens, calendar: calendar))
        }

        let counts = parts(DayCloseHeader.text(
            done: input.tasks.done, left: input.tasks.left, focusMinutes: nil, habits: nil
        ))
        if counts.isEmpty == false { add(.tally(counts), opens: BriefingDoor.close(input.day)) }
        if let focus = duration(minutes: input.focusMinutes ?? 0, calendar: calendar) {
            add(.focus(focus), opens: BriefingDoor.focus)
        }
        if let habits = input.habits, habits.due > 0 { add(.habitsKept(habits), opens: BriefingDoor.habits) }
        if input.tasks.moved > 0 {
            let allTomorrow = input.movedToTomorrow == input.tasks.moved
            add(.moved(input.tasks.moved, to: allTomorrow ? .tomorrow : .several), opens: BriefingDoor.week)
        }
        if let start = input.tomorrowStartsAt { add(.tomorrow(firstAt: start), opens: BriefingDoor.week) }
        return Briefing(kind: .night, date: input.day, lines: lines, calendar: calendar)
    }

    // MARK: Now

    static func now(_ input: NowBriefingInput, calendar: Calendar = .current) -> Briefing {
        var lines: [BriefingLine] = []
        let current = currentLine(input, calendar: calendar)
        if let current { lines.append(current) }

        // An event about to start is the first line already.
        let shown: BriefingItem? = if case .next(let item, _)? = current?.content { item } else { nil }
        let next = shown ?? input.agenda.first { $0.name.kind == .event || $0.opens != current?.opens }
        if shown == nil, let next, let start = next.startAt {
            lines.append(upcoming(next, start: start, now: input.now, calendar: calendar))
        }
        // "Free until 3:00 PM" beside "Next · 3:00 PM" would say it twice.
        if lines.isEmpty == false, let free = input.freeUntil, free > input.now, free != next?.startAt {
            lines.append(BriefingLine(.freeUntil(free), opens: BriefingDoor.day, calendar: calendar))
        }
        return Briefing(kind: .now, date: input.now, lines: lines, calendar: calendar)
    }

    private static func currentLine(_ input: NowBriefingInput, calendar: Calendar) -> BriefingLine? {
        func line(_ content: BriefingContent, opens: ResolvedRecordRoute) -> BriefingLine {
            BriefingLine(content, opens: opens, calendar: calendar)
        }
        switch input.choice {
        case .focusRunning(let focus), .focusEnded(let focus):
            let door = BriefingDoor.session(focus.sessionID)
            let name = BriefingName(kind: .session, title: input.focusTitle ?? String(localized: "Focus session"))
            switch input.focus {
            case .ended(let time): return line(.focusDone(time), opens: door)
            case .minutesLeft(let minutes): return line(.now(name, .minutesLeft(minutes)), opens: door)
            case .minutesDone(let minutes): return line(.now(name, minutes > 0 ? .minutes(minutes) : nil), opens: door)
            case .paused: return line(.now(name, .paused), opens: door)
            case nil: return line(.now(name, nil), opens: door)
            }
        case .event(let event):
            let name = BriefingName(kind: .event, title: event.title)
            guard event.startAt > input.now else { return line(.now(name, .until(event.endAt)), opens: BriefingDoor.day) }
            let item = BriefingItem(name: name, startAt: event.startAt, opens: BriefingDoor.day)
            return upcoming(item, start: event.startAt, now: input.now, calendar: calendar)
        case .dose(let dose):
            return line(.doses(max(1, input.doseCount), at: dose.scheduledAt), opens: BriefingDoor.care)
        case .task(let task):
            let minutes = input.taskMinutes.flatMap { $0 > 0 ? BriefingContent.NowFact.minutes($0) : nil }
            return line(.now(BriefingName(kind: .task, title: task.title), minutes), opens: BriefingDoor.task(task.id))
        case .routine(let routine):
            return line(
                .now(BriefingName(kind: .routine, title: routine.title), nil), opens: BriefingDoor.routine(routine.id)
            )
        case .allDone(let count):
            return count > 0 ? line(.allDone(count), opens: BriefingDoor.close(input.now)) : nil
        case .nothingPlanned:
            guard !input.held.isEmpty else { return nil }
            return line(.tally([String(localized: "Pick what’s next")]), opens: BriefingDoor.day)
        }
    }

    private static func upcoming(_ item: BriefingItem, start: Date, now: Date, calendar: Calendar) -> BriefingLine {
        // Rounded up, as the Now card counts.
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        return BriefingLine(
            .next(item, minutesAway: (1...countdownMinutes).contains(minutes) ? minutes : nil),
            opens: item.opens, calendar: calendar
        )
    }

    // MARK: Week

    static func week(_ input: WeekBriefingInput, calendar: Calendar = .current) -> Briefing {
        var lines: [BriefingLine] = []
        func add(_ content: BriefingContent, opens: ResolvedRecordRoute) {
            lines.append(BriefingLine(content, opens: opens, calendar: calendar))
        }

        var counts: [String] = []
        if input.finishedCount > 0 { counts.append(String(localized: "\(input.finishedCount) done")) }
        if input.openCount > 0 { counts.append(String(localized: "\(input.openCount) open")) }
        if counts.isEmpty == false { add(.tally(counts), opens: BriefingDoor.review) }
        if let focus = input.focus { add(.focus(focus), opens: BriefingDoor.focus) }
        let habits = input.habits.filter { $0.daysDone > 0 }.prefix(mostHabits)
        if habits.isEmpty == false { add(.habitWeek(Array(habits)), opens: BriefingDoor.habits) }
        if input.movedToNextWeek > 0 { add(.moved(input.movedToNextWeek, to: .nextWeek), opens: BriefingDoor.week) }
        return Briefing(kind: .week, date: input.weekStart, lines: lines, calendar: calendar)
    }

    // MARK: Catch-up

    static func catchUp(_ input: CatchUpBriefingInput, calendar: Calendar = .current) -> Briefing {
        var lines: [BriefingLine] = []
        func add(_ content: BriefingContent, opens: ResolvedRecordRoute) {
            lines.append(BriefingLine(content, opens: opens, calendar: calendar))
        }

        if input.olderCount > 0 {
            let oldest = input.oldestDays.flatMap { $0 > 0 ? $0 : nil }
            add(.waiting(input.olderCount, oldestDays: oldest), opens: BriefingDoor.backlog)
        }
        if let reconnect = input.reconnect {
            add(.reconnect(reconnect.name, reconnect.offer), opens: BriefingDoor.habit(reconnect.habitID))
        }
        let today = parts(MorningBriefLine.text(
            plannedCount: input.plannedToday, estimate: 0, firstAt: nil, calendar: calendar
        ))
        if today.isEmpty == false { add(.today(today), opens: BriefingDoor.day) }
        // Two days away is a weekend, not an absence.
        if let days = input.daysAway, days >= EasingBack.shortestAbsence {
            lines.insert(BriefingLine(.away(days: days), opens: nil, calendar: calendar), at: 0)
        }
        return Briefing(kind: .catchUp, date: input.now, lines: lines, calendar: calendar)
    }

    // MARK: Words shared with the notifications and rituals

    /// "4 planned · 5h 20m" as its two facts.
    private static func parts(_ line: String?) -> [String] {
        line?.components(separatedBy: RowFact.separator) ?? []
    }

    /// "1h 40m", as the morning line writes a day's size.
    private static func duration(minutes: Int, calendar: Calendar) -> String? {
        MorningBriefLine.text(
            plannedCount: 0, estimate: TimeInterval(minutes * 60), firstAt: nil, calendar: calendar
        )
    }
}

/// Where a line leads, through the same resolver Eva's records use.
enum BriefingDoor {
    static let day = screen(.planDay, in: .plan)
    static let week = screen(.planWeek, in: .plan)
    static let backlog = screen(.backlog, in: .plan)
    static let focus = screen(.focusHistory, in: .plan)
    static let review = screen(.weeklyReview, in: .plan)
    static let habits = screen(.habitBoard, in: .track)
    static let care = screen(.careLibrary, in: .track)

    static func close(_ day: Date) -> ResolvedRecordRoute { screen(.dayClose(day), in: .home) }
    static func task(_ id: UUID) -> ResolvedRecordRoute { record(.task, id) }
    static func habit(_ id: UUID) -> ResolvedRecordRoute { record(.habit, id) }
    static func routine(_ id: UUID) -> ResolvedRecordRoute { record(.routine, id) }
    static func session(_ id: UUID) -> ResolvedRecordRoute { record(.focusSession, id) }

    private static func screen(_ route: AppRoute, in destination: Destination) -> ResolvedRecordRoute {
        ResolvedRecordRoute(destination: destination, route: route, requiresProtectedJournalOpen: false)
    }

    private static func record(_ kind: RecordKind, _ id: UUID) -> ResolvedRecordRoute {
        RecordRouteResolver.resolve(EvaRecordReference(kind: kind, recordID: id, title: ""))
    }
}
