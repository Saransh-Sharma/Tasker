import Foundation
import LifeBoardDomain

/// One row of a proposal, as far as a day timeline cares: which task, where it
/// was when the proposal was made, and where it would go.
struct ProposalDayChange: Identifiable, Equatable, Sendable {
    struct Place: Equatable, Sendable {
        var dueDate: Date?
        var start: Date?
        var end: Date?
        var estimate: TimeInterval?

        /// A start at midnight is a day, not a time.
        func clockStart(calendar: Calendar) -> Date? {
            start.flatMap { TaskScheduleNormalizer.isDateOnly($0, calendar: calendar) ? nil : $0 }
        }

        var length: TimeInterval? {
            if let start, let end, end > start { return end.timeIntervalSince(start) }
            return estimate.flatMap { $0 > 0 ? $0 : nil }
        }
    }

    enum Target: Equatable, Sendable {
        case timed(DateInterval)
        /// A day without a time. `keepsClock` when the move carries the task's
        /// time of day along.
        case day(Date, keepsClock: Bool)
        /// Nothing about when: a title, a project, a completion.
        case none
    }

    let id: UUID
    /// `nil` for a task the proposal would create.
    let taskID: UUID?
    let title: String
    let before: Place?
    let target: Target
}

struct ProposalNotPlaced: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    /// "No 90 min slot".
    let reason: String
}

/// A proposal laid over one day: what it would draw, what it would move away,
/// and whether the plan has changed underneath it. Pure; it saves nothing.
struct ProposalDayPreview: Equatable, Sendable {
    struct Ghost: Identifiable, Equatable, Sendable {
        enum Origin: Equatable, Sendable {
            case time(Date)
            case noTime
            case new
        }

        let id: UUID
        let title: String
        let interval: DateInterval
        let origin: Origin
    }

    var ghosts: [Ghost] = []
    /// What the canvas draws now and the proposal would move: a block's id, or
    /// `task:` and the task's id for a timed task without a block.
    var originIDs: Set<String> = []
    /// Tasks that land on this day with no time.
    var anytime: [String] = []
    var notPlaced: [ProposalNotPlaced] = []
    var staleIDs: Set<UUID> = []
    /// The ghosts' hours, kept inside the day, so the canvas can reach them.
    var spans: [DateInterval] = []
    /// Saved, and about to be replaced by the real blocks.
    var isSettling = false

    var isStale: Bool { staleIDs.isEmpty == false }

    static let unknownLength: TimeInterval = 30 * 60

    /// - Parameter staleIDs: rows whose task has changed since, as the owner of
    ///   the proposal judges it. They are not drawn.
    static func build(
        changes: [ProposalDayChange],
        notPlaced: [ProposalNotPlaced],
        day: PlanningDay,
        blocks: [InternalTimeBlock],
        tasks: [PlanningTaskSummary],
        staleIDs: Set<UUID>,
        now: Date,
        calendar: Calendar = .current
    ) -> ProposalDayPreview {
        var preview = ProposalDayPreview()
        preview.notPlaced = notPlaced
        preview.staleIDs = staleIDs.intersection(changes.map(\.id))
        guard let dayStart = day.startDate(calendar: calendar),
              let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return preview }

        for change in changes where change.target != .none && preview.staleIDs.contains(change.id) == false {
            let linked = blocks.filter { $0.taskID != nil && $0.taskID == change.taskID }
            let landing = interval(of: change, blockStart: linked.first?.startAt, now: now, calendar: calendar)
            if let landing, landing.start >= dayStart, landing.start < nextDay {
                preview.ghosts.append(Ghost(
                    id: change.id, title: change.title, interval: landing,
                    origin: origin(of: change, blockStart: linked.first?.startAt, calendar: calendar)
                ))
            } else if landing == nil, case .day(let date, _) = change.target, calendar.isDate(date, inSameDayAs: dayStart) {
                preview.anytime.append(change.title)
            }
            preview.originIDs.formUnion(origins(of: change, landing: landing, on: dayStart, linked: linked, tasks: tasks, calendar: calendar))
        }

        // A minute short of midnight, which the canvas would read as hour 0.
        let last = nextDay.addingTimeInterval(-60)
        preview.spans = preview.ghosts.map { ghost in
            let start = min(ghost.interval.start, last)
            return DateInterval(start: start, end: max(start, min(ghost.interval.end, last)))
        }
        return preview
    }

    /// Every day the proposal puts something on or takes something from.
    static func days(for changes: [ProposalDayChange], now: Date, calendar: Calendar = .current) -> [PlanningDay] {
        let dates = changes.filter { $0.target != .none }.flatMap { change in
            [targetDate(of: change), change.before?.clockStart(calendar: calendar)].compactMap { $0 }
        }
        return Set(dates.map { calendar.startOfDay(for: $0) }).sorted()
            .map { PlanningDay(date: $0, timeZone: calendar.timeZone, calendar: calendar) }
    }

    /// The first day that has something to draw; `nil` when nothing moves.
    static func openingDay(for changes: [ProposalDayChange], now: Date, calendar: Calendar = .current) -> PlanningDay? {
        let landings = changes.compactMap { interval(of: $0, blockStart: nil, now: now, calendar: calendar)?.start }
        let first = landings.min() ?? changes.compactMap(targetDate).min()
        return first.map { PlanningDay(date: $0, timeZone: calendar.timeZone, calendar: calendar) }
    }

    private static func targetDate(of change: ProposalDayChange) -> Date? {
        switch change.target {
        case .timed(let interval): interval.start
        case .day(let date, _): date
        case .none: nil
        }
    }

    /// Where the change lands on the clock; `nil` when it has no time. A move
    /// to a day keeps the task's time unless it has gone by, as the move does.
    private static func interval(
        of change: ProposalDayChange,
        blockStart: Date?,
        now: Date,
        calendar: Calendar
    ) -> DateInterval? {
        switch change.target {
        case .timed(let interval):
            return interval
        case .day(let date, let keepsClock):
            guard keepsClock, let source = change.before?.clockStart(calendar: calendar) ?? blockStart else { return nil }
            let parts = calendar.dateComponents([.hour, .minute], from: source)
            guard let start = calendar.date(
                bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: date
            ), start >= now else { return nil }
            return DateInterval(start: start, duration: change.before?.length ?? unknownLength)
        case .none:
            return nil
        }
    }

    private static func origin(of change: ProposalDayChange, blockStart: Date?, calendar: Calendar) -> Ghost.Origin {
        if change.taskID == nil { return .new }
        return (change.before?.clockStart(calendar: calendar) ?? blockStart).map(Ghost.Origin.time) ?? .noTime
    }

    private static func origins(
        of change: ProposalDayChange,
        landing: DateInterval?,
        on dayStart: Date,
        linked: [InternalTimeBlock],
        tasks: [PlanningTaskSummary],
        calendar: Calendar
    ) -> [String] {
        guard let taskID = change.taskID else { return [] }
        if linked.isEmpty == false {
            return linked.filter { $0.startAt != landing?.start }.map { $0.id.uuidString }
        }
        guard let start = tasks.first(where: { $0.id == taskID })?.scheduledStartAt,
              start != landing?.start,
              calendar.isDate(start, inSameDayAs: dayStart) else { return [] }
        return [PlanningFixedCommitment.taskIDPrefix + taskID.uuidString]
    }
}

/// The words on a ghost: a title and one fact, where it comes from.
enum ProposalPreviewCopy {
    static func fact(_ ghost: ProposalDayPreview.Ghost, calendar: Calendar = .current) -> String {
        switch ghost.origin {
        case .time(let date): String(localized: "from \(place(date, for: ghost, calendar: calendar))")
        case .noTime: String(localized: "had no time")
        case .new: String(localized: "New")
        }
    }

    static func spoken(_ ghost: ProposalDayPreview.Ghost, calendar: Calendar = .current) -> String {
        let start = clock(ghost.interval.start, calendar: calendar)
        let end = clock(ghost.interval.end, calendar: calendar)
        let origin = switch ghost.origin {
        case .time(let date): String(localized: "was \(place(date, for: ghost, calendar: calendar))")
        case .noTime: String(localized: "had no time")
        case .new: String(localized: "new")
        }
        return String(localized: "Proposed: \(ghost.title), \(start) to \(end), \(origin)")
    }

    static func hours(_ ghost: ProposalDayPreview.Ghost, calendar: Calendar = .current) -> String {
        "\(clock(ghost.interval.start, calendar: calendar))–\(clock(ghost.interval.end, calendar: calendar))"
    }

    static func day(_ day: PlanningDay, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date = day.startDate(calendar: calendar) else { return "" }
        let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day
        switch offset {
        case 0: return String(localized: "Today")
        case 1: return String(localized: "Tomorrow")
        default: return date.formatted(style(calendar).weekday(.abbreviated).day())
        }
    }

    /// The time, with its day when that is not the ghost's own.
    private static func place(_ date: Date, for ghost: ProposalDayPreview.Ghost, calendar: Calendar) -> String {
        let time = clock(date, calendar: calendar)
        guard calendar.isDate(date, inSameDayAs: ghost.interval.start) == false else { return time }
        return date.formatted(style(calendar).weekday(.abbreviated)) + " " + time
    }

    private static func clock(_ date: Date, calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(
            date: .omitted, time: .shortened,
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ))
    }

    private static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone)
    }
}
