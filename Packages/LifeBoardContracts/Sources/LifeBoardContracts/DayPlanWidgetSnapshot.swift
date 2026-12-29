import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

public extension AppGroupConstants {
    static let dayPlanWidgetFileName = "DayPlanWidgetSnapshot.json"

    static var dayPlanWidgetURL: URL? {
        containerURL?.appendingPathComponent(dayPlanWidgetFileName)
    }
}

/// What the day widget needs to stay true for a week without the app: each
/// day's leading task and size. It sits beside `TaskListWidgetSnapshot`, in its
/// own file, so an older snapshot still reads.
public struct DayPlanWidgetSnapshot: Codable, Equatable, Sendable {
    public static let widgetKind = "DayPlanWidget"
    /// Today and the six days after it.
    public static let dayCount = 7

    public struct Lead: Codable, Equatable, Sendable {
        public let id: UUID
        public let title: String
        /// `nil` when the task has a day but no time.
        public let time: Date?

        public init(id: UUID, title: String, time: Date?) {
            self.id = id
            self.title = title
            self.time = time
        }
    }

    public struct Day: Codable, Equatable, Sendable {
        /// Midnight at the start of the day.
        public let date: Date
        public let lead: Lead?
        public let plannedCount: Int
        public let plannedMinutes: Int

        public init(date: Date, lead: Lead?, plannedCount: Int, plannedMinutes: Int) {
            self.date = date
            self.lead = lead
            self.plannedCount = plannedCount
            self.plannedMinutes = plannedMinutes
        }
    }

    /// One day as Home reads it: the tasks its Now card chooses from, and the
    /// estimate of every task open that day (`nil` for one without).
    public struct Plan {
        public let ready: [NowSelector.TaskItem]
        public let estimates: [TimeInterval?]

        public init(ready: [NowSelector.TaskItem], estimates: [TimeInterval?]) {
            self.ready = ready
            self.estimates = estimates
        }
    }

    /// The first is the day this was written.
    public let days: [Day]
    public let finishedToday: Int
    /// The day this was written has been closed.
    public let isClosed: Bool

    public init(days: [Day], finishedToday: Int, isClosed: Bool) {
        self.days = days
        self.finishedToday = finishedToday
        self.isClosed = isClosed
    }

    /// - Parameter plan: the plan at a moment: `now` for today, midnight for
    ///   each day after it.
    public static func make(
        now: Date, finishedToday: Int, isClosed: Bool, calendar: Calendar = .current, plan: (Date) -> Plan
    ) -> DayPlanWidgetSnapshot {
        let today = calendar.startOfDay(for: now)
        let days = (0..<dayCount).compactMap { offset -> Day? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            let read = plan(offset == 0 ? now : date)
            let lead = NowSelector.leadTask(in: read.ready, calendar: calendar)
            let seconds = read.estimates.reduce(0) { $0 + max(0, $1 ?? 0) }
            return Day(
                date: date,
                lead: lead.map { Lead(id: $0.id, title: $0.title, time: time(of: $0, calendar: calendar)) },
                // A task put down to continue can lead a day it is not planned on.
                plannedCount: max(read.estimates.count, read.ready.count),
                plannedMinutes: Int((seconds / 60).rounded())
            )
        }
        return .init(days: days, finishedToday: finishedToday, isClosed: isClosed)
    }

    /// Writes the snapshot and reloads the widget, only when something changed.
    /// - Parameter canRead: false when the plan could not be read, which must
    ///   not be shown as an empty day.
    public static func publish(
        now: Date, finishedToday: Int, isClosed: Bool, canRead: Bool, plan: (Date) -> Plan
    ) {
        guard canRead else { return }
        let next = make(now: now, finishedToday: finishedToday, isClosed: isClosed, plan: plan)
        guard next != load(), next.save() else { return }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
        #endif
    }

    public static func load(from url: URL? = AppGroupConstants.dayPlanWidgetURL) -> DayPlanWidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DayPlanWidgetSnapshot.self, from: data)
    }

    /// Readable while the phone is locked: that is where the widget is drawn.
    @discardableResult
    public func save(to url: URL? = AppGroupConstants.dayPlanWidgetURL) -> Bool {
        guard let url, let data = try? JSONEncoder().encode(self) else { return false }
        return (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }

    /// Midnight stands for a day with no time, as it does for `NowSelector`.
    private static func time(of task: NowSelector.TaskItem, calendar: Calendar) -> Date? {
        [task.startAt, task.dueAt].compactMap { $0 }.first { $0 != calendar.startOfDay(for: $0) }
    }
}

/// What the day widget says from one moment on.
public enum DayPlanWidgetState: Equatable, Sendable {
    /// Before the day's first task is done.
    case first(DayPlanWidgetSnapshot.Lead)
    case next(DayPlanWidgetSnapshot.Lead)
    /// Work today, none of it ready to start.
    case planned(count: Int, minutes: Int)
    case nothingPlanned
    case allDone(count: Int)
    /// Today is closed.
    case tomorrow(count: Int)
    /// The app has not run for a week, or has never run.
    case unknown
}

public enum DayPlanWidgetTimeline {
    public struct Moment: Equatable, Sendable {
        public let date: Date
        public let state: DayPlanWidgetState
        /// The same moment without a task's name, for a locked phone.
        public let lockedState: DayPlanWidgetState

        public init(date: Date, state: DayPlanWidgetState, lockedState: DayPlanWidgetState) {
            self.date = date
            self.state = state
            self.lockedState = lockedState
        }
    }

    /// Now, then each midnight the snapshot knows about. No code runs at those
    /// moments, so tomorrow's first task has to be in the timeline already.
    public static func moments(
        now: Date, snapshot: DayPlanWidgetSnapshot?, calendar: Calendar = .current
    ) -> [Moment] {
        let unknown = Moment(date: now, state: .unknown, lockedState: .unknown)
        guard let snapshot,
              let index = snapshot.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: now) }) else {
            return [unknown]
        }
        var moments = snapshot.days.indices.dropFirst(index).map { position in
            moment(at: position == index ? now : snapshot.days[position].date, day: position, in: snapshot)
        }
        if let last = snapshot.days.last?.date, let end = calendar.date(byAdding: .day, value: 1, to: last) {
            moments.append(Moment(date: end, state: .unknown, lockedState: .unknown))
        }
        return moments
    }

    private static func moment(at date: Date, day index: Int, in snapshot: DayPlanWidgetSnapshot) -> Moment {
        let day = snapshot.days[index]
        // What was finished and closed belongs to the day the app wrote.
        let isWrittenDay = index == 0
        if isWrittenDay, snapshot.isClosed, snapshot.days.indices.contains(1) {
            let tomorrow = DayPlanWidgetState.tomorrow(count: snapshot.days[1].plannedCount)
            return Moment(date: date, state: tomorrow, lockedState: tomorrow)
        }
        let finished = isWrittenDay ? snapshot.finishedToday : 0
        let size: DayPlanWidgetState = if day.plannedCount > 0 {
            .planned(count: day.plannedCount, minutes: day.plannedMinutes)
        } else {
            finished > 0 ? .allDone(count: finished) : .nothingPlanned
        }
        guard let lead = day.lead else { return Moment(date: date, state: size, lockedState: size) }
        return Moment(date: date, state: finished == 0 ? .first(lead) : .next(lead), lockedState: size)
    }
}

/// The widget's words, kept apart so the view can drop the label before a fact.
public struct DayPlanWidgetCopy: Equatable, Sendable {
    /// The first thing to go when the text is large.
    public let label: String?
    /// A task's title: the only private part, and the only part that may shorten.
    public let title: String?
    /// Never dropped or shortened.
    public let fact: String?

    public init(_ state: DayPlanWidgetState, locale: Locale = .current, timeZone: TimeZone = .current) {
        switch state {
        case .first(let lead):
            label = String(localized: "First")
            title = lead.title
            fact = Self.time(lead.time, locale: locale, timeZone: timeZone)
        case .next(let lead):
            label = String(localized: "Next")
            title = lead.title
            fact = Self.time(lead.time, locale: locale, timeZone: timeZone)
        case .planned(let count, let minutes):
            label = nil
            title = nil
            let planned = String(localized: "\(count) planned")
            fact = minutes > 0 ? "\(planned) · \(Self.duration(minutes, locale: locale))" : planned
        case .nothingPlanned:
            label = nil
            title = nil
            fact = String(localized: "Nothing planned")
        case .allDone(let count):
            label = String(localized: "All done")
            title = nil
            fact = String(localized: "\(count) of \(count) today")
        case .tomorrow(let count):
            label = nil
            title = nil
            // Not a label: "3 planned" alone would read as today.
            fact = count > 0
                ? String(localized: "Tomorrow · \(count) planned")
                : String(localized: "Tomorrow · Nothing planned")
        case .unknown:
            label = nil
            title = nil
            fact = String(localized: "Open LifeBoard")
        }
    }

    /// "First · Write proposal · 9:00 AM"
    public var line: String { [label, title, fact].compactMap { $0 }.joined(separator: " · ") }

    private static func time(_ date: Date?, locale: Locale, timeZone: TimeZone) -> String? {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = timeZone
        return date?.formatted(style)
    }

    /// "5h 20m"
    private static func duration(_ minutes: Int, locale: Locale) -> String {
        Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .narrow).locale(locale))
    }
}
