import Foundation
import LifeBoardDomain

/// A deliberate empty calendar selection isn't a zero-event calendar. Only
/// complete, permitted reads can support a statement about available time.
enum BriefingCalendarStatus: Equatable, Sendable {
    case available, noneSelected, denied, failed
}

struct BriefingDay: Equatable, Sendable {
    enum Detail: Equatable, Sendable {
        case task(PlanningTaskSummary)
        case event(CalendarCommitment)
        case block(InternalTimeBlock)
        case overlap([CalendarCommitment], Date, Date)
        case shortfall(PlanningTaskSummary, TimeInterval)
        case overrun(TimeInterval)

        var taskID: UUID? {
            switch self {
            case .task(let task), .shortfall(let task, _): task.id
            case .block(let block): block.taskID
            default: nil
            }
        }
    }

    let now: Date
    let calendar: Calendar
    let status: BriefingCalendarStatus
    let working: [DateInterval]
    let blocks: [InternalTimeBlock]
    let planned: [PlanningTaskSummary]
    let earlier: [PlanningTaskSummary]
    let deadlines: [PlanningTaskSummary]
    let unplanned: Set<UUID>
    let busy: [CalendarCommitment]
    let capacityKnown: Bool
    var unavailable: [String] = []

    init(
        tasks: [PlanningTaskSummary], events: [CalendarCommitment], blocks: [InternalTimeBlock],
        working: [DateInterval], status: BriefingCalendarStatus, now: Date, calendar: Calendar
    ) {
        self.now = now
        self.calendar = calendar
        self.status = status
        self.working = working
        self.blocks = blocks
        var ids = Set<UUID>()
        let unique = tasks.filter { ids.insert($0.id).inserted }
        let planned = TodaysOpenTasks.all(in: unique, on: now, calendar: calendar)
        self.planned = planned
        earlier = FromEarlier.tasks(in: unique, now: now, calendar: calendar)
        let unplanned = TodaysOpenTasks.unplannedDeadlines(in: unique, through: now, calendar: calendar)
        self.unplanned = Set(unplanned.map(\.id))
        let end = calendar.dateInterval(of: .day, for: now)?.end ?? now
        let arrived = Set(unplanned.map(\.id) + planned.map(\.id) + earlier.map(\.id))
        deadlines = unique.filter { arrived.contains($0.id) && ($0.dueDate ?? .distantFuture) < end }
            .sorted(by: Self.earlierDeadline)
        let start = calendar.startOfDay(for: now)
        capacityKnown = status == .available && events.allSatisfy {
            $0.isAllDay || $0.eventState == .cancelled || $0.participation == .declined
                || $0.availability == "0" || $0.availability == "1"
        }
        var occurrences = Set<String>()
        busy = status == .available ? events.filter {
            // EventKit's explicit Busy. Unknown, tentative and free never
            // create an overlap or count toward the three-event threshold.
            $0.availability == "0" && !$0.isAllDay && $0.eventState != .cancelled
                && $0.participation != .declined && $0.duration > 0 && $0.startAt < end && $0.endAt > start
                && occurrences.insert($0.occurrenceKey(calendar: calendar, timeZone: calendar.timeZone)).inserted
        }.sorted { $0.startAt == $1.startAt ? $0.id < $1.id : $0.startAt < $1.startAt } : []
    }

    static func earlierDeadline(_ a: PlanningTaskSummary, _ b: PlanningTaskSummary) -> Bool {
        if a.dueDate == b.dueDate { return a.id.uuidString < b.id.uuidString }
        return (a.dueDate ?? .distantFuture) < (b.dueDate ?? .distantFuture)
    }

    var showsTimeline: Bool { busy.count >= 3 && !working.isEmpty }

    var estimate: TimeInterval? {
        guard !planned.isEmpty, planned.allSatisfy({ ($0.estimatedDuration ?? 0) > 0 }) else { return nil }
        return SlippingDay.work(in: planned)
    }

    var overrun: TimeInterval? {
        guard capacityKnown, !working.isEmpty, let estimate else { return nil }
        let events = busy.map {
            PlanningFixedCommitment(id: $0.id, title: $0.title, startAt: $0.startAt, endAt: $0.endAt, source: .externalCalendar)
        }
        let facts = HomeDayFacts(
            day: now, openTaskCount: planned.count, plannedDuration: estimate, workingIntervals: working,
            busy: SlippingDay.busy(blocks: blocks, events: events, tasks: planned)
        )
        return SlippingDay.overrun(in: facts, now: now, calendar: calendar)
    }

    /// Full occurrence intervals stay available even for an event already
    /// underway. Half-open intersections keep adjacent meetings disjoint.
    private struct Conflict {
        let action: Date
        let end: Date
        let key: String
        let detail: Detail

        func precedes(_ other: Conflict) -> Bool {
            if action != other.action { return action < other.action }
            if end != other.end { return end < other.end }
            return key < other.key
        }
    }

    private var overlap: Conflict? {
        var active: [CalendarCommitment] = []
        var best: Conflict?
        for event in busy where event.endAt > now {
            active.removeAll { $0.endAt <= event.startAt }
            active.append(event)
            guard active.count > 1, let end = active.map(\.endAt).min() else { continue }
            let candidate = Conflict(
                action: max(event.startAt, now), end: end, key: event.id,
                detail: .overlap(active, event.startAt, end)
            )
            if best.map({ candidate.precedes($0) || (candidate.action == $0.action && candidate.end == $0.end) }) ?? true {
                best = candidate
            }
        }
        return best
    }

    private func deadlineConflict(_ task: PlanningTaskSummary) -> Conflict? {
        guard capacityKnown, !working.isEmpty,
              let due = task.dueDate, due > now, calendar.isDate(due, inSameDayAs: now),
              !TaskScheduleNormalizer.isDateOnly(due, calendar: calendar),
              let work = task.estimatedDuration, work > 0 else { return nil }
        let window = DateInterval(start: now, end: due)
        let hours = working.compactMap { $0.intersection(with: window) }.filter { $0.duration > 0 }
        let booked = busy.map { DateInterval(start: $0.startAt, end: $0.endAt) }
            + blocks.filter { $0.isFixed && $0.taskID != task.id }.map { DateInterval(start: $0.startAt, end: $0.endAt) }
        let available = hours.isEmpty ? 0 : HomeDaySize.timeLeft(
            workingIntervals: hours, busy: booked, now: now, calendar: calendar
        )
        guard work > available else { return nil }
        return Conflict(
            action: max(now, due.addingTimeInterval(-work)), end: due, key: task.id.uuidString,
            detail: .shortfall(task, work - available)
        )
    }

    var commitments: [Detail] {
        var timed: [(start: Date, key: String, detail: Detail)] = []
        var scheduled = Set<UUID>()
        for task in planned {
            guard let start = task.scheduledStartAt, start >= now,
                  !TaskScheduleNormalizer.isDateOnly(start, calendar: calendar),
                  calendar.isDate(start, inSameDayAs: now) else { continue }
            timed.append((start, task.id.uuidString, .task(task)))
            scheduled.insert(task.id)
        }
        for block in blocks where block.startAt >= now && calendar.isDate(block.startAt, inSameDayAs: now) {
            if let id = block.taskID, !scheduled.insert(id).inserted { continue }
            timed.append((block.startAt, block.id.uuidString, .block(block)))
        }
        for event in busy where event.startAt >= now {
            timed.append((event.startAt, event.id, .event(event)))
        }
        return timed.sorted {
            $0.start == $1.start ? $0.key < $1.key : $0.start < $1.start
        }.map(\.detail)
    }

    var details: [Detail] {
        var result: [Detail] = []
        let conflicts = deadlines.compactMap(deadlineConflict) + [overlap].compactMap { $0 }
        if let conflict = conflicts.min(by: { $0.precedes($1) }) { result.append(conflict.detail) }
        let upcoming = commitments.filter { item in
            guard let id = item.taskID else { return true }
            return !result.contains { $0.taskID == id }
        }
        if let first = upcoming.first {
            result.append(first)
        } else if let first = planned.first(where: { task in !result.contains { $0.taskID == task.id } }) {
            result.append(.task(first))
        }
        if result.count < 2 {
            if let overrun {
                result.append(.overrun(overrun))
            } else if let next = upcoming.dropFirst().first {
                result.append(next)
            }
        }
        return result
    }
}

/// A saved close, distinct from the live checklist. Draft decisions belong to
/// the controls and never change the recap or tomorrow's saved work.
struct BriefingSavedNight: Equatable, Sendable {
    let tasks: DayCloseTaskFacts
    let finished: [DayCloseCompletionMark]
    let moved: Set<UUID>
    let open: [PlanningTaskSummary]

    @MainActor
    init(store: DayCloseStore) {
        finished = store.ribbon?.completionMarks ?? []
        let receipt = store.alreadyClosed ? store.appliedReceipt : nil
        let done = Set(finished.map(\.id)).union(receipt?.completedTaskIDs ?? [])
        let visible = store.unfinished.filter { !done.contains($0.id) }
        let moved = store.evening.movedEarlier.union(receipt?.movedTaskIDs ?? []).subtracting(done)
        self.moved = moved
        open = visible.filter { !moved.contains($0.id) }.sorted(by: BriefingDay.earlierDeadline)
        tasks = DayCloseTaskFacts(
            done: store.ribbon?.summary.completedCount == nil && done.isEmpty ? nil : done.count,
            left: open.count, moved: moved.count
        )
    }
}

/// Retain the measured absence for one local day. Reopening Home does not
/// replace it with the zero-day gap since that morning.
enum BriefingReturn {
    private static let key = "lifeboardBriefingReturnV1"

    static func record(
        daysAway: Int, now: Date, defaults: UserDefaults = .standard, calendar: Calendar = .current
    ) {
        if daysAway >= EasingBack.shortestAbsence {
            defaults.set([calendar.startOfDay(for: now).timeIntervalSince1970, Double(daysAway)], forKey: key)
        } else if days(now: now, defaults: defaults, calendar: calendar) == nil {
            defaults.removeObject(forKey: key)
        }
    }

    static func days(now: Date = Date(), defaults: UserDefaults = .standard, calendar: Calendar = .current) -> Int? {
        guard let pair = defaults.array(forKey: key) as? [Double], pair.count == 2,
              pair[0] == calendar.startOfDay(for: now).timeIntervalSince1970 else { return nil }
        return Int(exactly: pair[1])
    }

    static func reference(_ kind: BriefingKind, at now: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: kind == .night ? RitualWindow.day(for: now, calendar: calendar) : now)
    }
}
