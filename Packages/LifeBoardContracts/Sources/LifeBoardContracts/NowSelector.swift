import Foundation

/// The one decision about what "Now" is, shared by Home, the widgets, the Watch
/// and the Live Activity so they cannot name different things.
///
/// Pure: the caller reads the stores and the clock. A dose carries no name on
/// purpose, so no surface can print one by accident.
public enum NowSelector {
    /// How far ahead an event takes the card.
    public static let eventLeadTime: TimeInterval = 30 * 60
    /// Anything longer is a backdrop to the day, not the next thing in it.
    public static let longestEvent: TimeInterval = 4 * 60 * 60

    public struct Focus: Equatable, Sendable {
        public let sessionID: UUID
        public let taskID: UUID?
        /// The planned time is used up; the session waits for an answer.
        public let hasEnded: Bool

        public init(sessionID: UUID, taskID: UUID?, hasEnded: Bool) {
            self.sessionID = sessionID
            self.taskID = taskID
            self.hasEnded = hasEnded
        }
    }

    public struct Event: Equatable, Sendable {
        public let id: String
        public let title: String
        public let startAt: Date
        public let endAt: Date

        public init(id: String, title: String, startAt: Date, endAt: Date) {
            self.id = id
            self.title = title
            self.startAt = startAt
            self.endAt = endAt
        }
    }

    public struct Dose: Equatable, Sendable {
        public let id: UUID
        public let scheduledAt: Date

        public init(id: UUID, scheduledAt: Date) {
            self.id = id
            self.scheduledAt = scheduledAt
        }
    }

    /// An open task on today's list that can be started.
    public struct TaskItem: Equatable, Sendable {
        public let id: UUID
        public let title: String
        public let isMustDo: Bool
        /// Put down with "Continue later".
        public let isSavedToContinue: Bool
        public let pinOrder: Int?
        public let startAt: Date?
        public let dueAt: Date?
        /// Higher comes first.
        public let priority: Int

        public init(
            id: UUID, title: String, isMustDo: Bool = false, isSavedToContinue: Bool = false,
            pinOrder: Int? = nil, startAt: Date? = nil, dueAt: Date? = nil, priority: Int = 0
        ) {
            self.id = id
            self.title = title
            self.isMustDo = isMustDo
            self.isSavedToContinue = isSavedToContinue
            self.pinOrder = pinOrder
            self.startAt = startAt
            self.dueAt = dueAt
            self.priority = priority
        }
    }

    public struct Routine: Equatable, Sendable {
        public let id: UUID
        public let title: String

        public init(id: UUID, title: String) {
            self.id = id
            self.title = title
        }
    }

    public struct Input: Equatable, Sendable {
        public var focus: Focus?
        public var events: [Event]
        /// Doses to log now.
        public var doses: [Dose]
        /// False hides every dose, whatever else is on the day.
        public var permitsSensitiveContent: Bool
        public var tasks: [TaskItem]
        public var routines: [Routine]
        /// Today's open tasks that cannot be started: waiting, paused or blocked.
        public var heldTaskCount: Int
        public var finishedCount: Int
        public var inboxCount: Int

        public init(
            focus: Focus? = nil, events: [Event] = [], doses: [Dose] = [],
            permitsSensitiveContent: Bool = false, tasks: [TaskItem] = [], routines: [Routine] = [],
            heldTaskCount: Int = 0, finishedCount: Int = 0, inboxCount: Int = 0
        ) {
            self.focus = focus
            self.events = events
            self.doses = doses
            self.permitsSensitiveContent = permitsSensitiveContent
            self.tasks = tasks
            self.routines = routines
            self.heldTaskCount = heldTaskCount
            self.finishedCount = finishedCount
            self.inboxCount = inboxCount
        }
    }

    public enum Choice: Equatable, Sendable {
        case focusRunning(Focus)
        case focusEnded(Focus)
        case event(Event)
        case dose(Dose)
        case task(TaskItem)
        /// A due routine leads only a day with no task to start.
        case routine(Routine)
        case nothingPlanned(inboxCount: Int)
        case allDone(finishedCount: Int)
    }

    /// The first of these that applies: focus, an event within half an hour or
    /// under way, a dose, a task, a routine, and then what the day amounts to.
    public static func select(_ input: Input, now: Date, calendar: Calendar = .current) -> Choice {
        if let focus = input.focus {
            return focus.hasEnded ? .focusEnded(focus) : .focusRunning(focus)
        }
        if let event = leadEvent(in: input.events, now: now) { return .event(event) }
        if input.permitsSensitiveContent,
           let dose = input.doses.min(by: { ($0.scheduledAt, $0.id.uuidString) < ($1.scheduledAt, $1.id.uuidString) }) {
            return .dose(dose)
        }
        if let task = leadTask(in: input.tasks, calendar: calendar) { return .task(task) }
        if let routine = input.routines.first { return .routine(routine) }
        if input.finishedCount > 0, input.heldTaskCount == 0 { return .allDone(finishedCount: input.finishedCount) }
        return .nothingPlanned(inboxCount: max(0, input.inboxCount))
    }

    /// Every eligible page in the same order as the single recommendation.
    /// Browsing never writes back to the input or changes other surfaces.
    public static func choices(_ input: Input, now: Date, calendar: Calendar = .current) -> [Choice] {
        if input.focus != nil { return [select(input, now: now, calendar: calendar)] }
        var choices = input.events.filter { eligible($0, now: now) }
            .sorted { ($0.startAt, $0.id) < ($1.startAt, $1.id) }
            .map(Choice.event)
        if input.permitsSensitiveContent {
            choices += input.doses.sorted {
                ($0.scheduledAt, $0.id.uuidString) < ($1.scheduledAt, $1.id.uuidString)
            }.map(Choice.dose)
        }
        choices += input.tasks.sorted { precedes($0, $1, calendar: calendar) }.map(Choice.task)
        if input.tasks.isEmpty { choices += input.routines.map(Choice.routine) }
        return choices.isEmpty ? [select(input, now: now, calendar: calendar)] : choices
    }

    private static func eligible(_ event: Event, now: Date) -> Bool {
        event.endAt > now && event.endAt > event.startAt
            && event.startAt <= now.addingTimeInterval(eventLeadTime)
            && event.endAt.timeIntervalSince(event.startAt) <= longestEvent
    }

    public static func leadEvent(in events: [Event], now: Date) -> Event? {
        events.filter { eligible($0, now: now) }
            .min { ($0.startAt, $0.id) < ($1.startAt, $1.id) }
    }

    /// The task to start next, whatever order the tasks arrive in: must-dos,
    /// then what was put down to continue, pinned, timed (earliest first) and
    /// the highest priority. Title settles the rest, so a relaunch keeps it.
    public static func leadTask(in tasks: [TaskItem], calendar: Calendar = .current) -> TaskItem? {
        tasks.min { precedes($0, $1, calendar: calendar) }
    }

    private static func precedes(_ lhs: TaskItem, _ rhs: TaskItem, calendar: Calendar) -> Bool {
        if lhs.isMustDo != rhs.isMustDo { return lhs.isMustDo }
        if lhs.isSavedToContinue != rhs.isSavedToContinue { return lhs.isSavedToContinue }
        let pins = (lhs.pinOrder ?? .max, rhs.pinOrder ?? .max)
        if pins.0 != pins.1 { return pins.0 < pins.1 }
        let times = (time(of: lhs, calendar: calendar), time(of: rhs, calendar: calendar))
        if times.0 != times.1 { return times.0 < times.1 }
        if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
        if lhs.title != rhs.title { return lhs.title < rhs.title }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    /// Midnight stands for a day with no time, which sorts after any time.
    private static func time(of task: TaskItem, calendar: Calendar) -> Date {
        [task.startAt, task.dueAt].compactMap { $0 }
            .first { $0 != calendar.startOfDay(for: $0) } ?? .distantFuture
    }
}
