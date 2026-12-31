import Foundation

/// The rows a move sheet or menu offers, in the one fixed order.
struct MoveOptions: Equatable, Sendable {
    struct Row: Equatable, Identifiable, Sendable {
        let kind: DecisionDestination
        /// `nil` for "Pick a day…", which needs a date first.
        let destination: MoveDestination?

        var id: DecisionDestination { kind }

        /// The one trailing fact: when "Later today" is.
        var time: Date? {
            guard case .laterToday(let start) = destination else { return nil }
            return start
        }
    }

    let rows: [Row]
    let more: [MoveSecondaryAction]

    static func available(
        for tasks: [MovableTask],
        now: Date,
        freeWindows: [FreeWindow],
        calendar: Calendar = .current
    ) -> MoveOptions {
        // A finished task has nowhere left to go.
        let open = tasks.filter { $0.isComplete == false }
        guard open.isEmpty == false else { return MoveOptions(rows: [], more: []) }

        let rows = DecisionDestination.allCases.compactMap { kind -> Row? in
            switch kind {
            case .today:
                guard open.contains(where: { $0.isPlanned(on: now, calendar: calendar) == false }) else { return nil }
                return Row(kind: kind, destination: .today)
            case .laterToday:
                let needed = open.reduce(0) { $0 + $1.duration }
                return laterStart(fitting: needed, now: now, windows: freeWindows, calendar: calendar)
                    .map { Row(kind: kind, destination: .laterToday(start: $0)) }
            case .tomorrow:
                return Row(kind: kind, destination: .tomorrow)
            case .pickDay:
                return Row(kind: kind, destination: nil)
            case .someday:
                guard open.contains(where: { $0.rests(as: .someday, calendar: calendar) == false }) else { return nil }
                return Row(kind: kind, destination: .someday)
            case .letGo:
                guard open.contains(where: { $0.rests(as: .archived, calendar: calendar) == false }) else { return nil }
                return Row(kind: kind, destination: .letGo)
            case .alreadyDone:
                return Row(kind: kind, destination: .alreadyDone)
            }
        }
        let more = MoveSecondaryAction.allCases.filter { action in
            action == .keepAsIs || open.contains { action.changes($0, now: now, calendar: calendar) }
        }
        return MoveOptions(rows: rows, more: more)
    }

    /// Several tasks run back to back, so one window has to hold all of them.
    private static func laterStart(
        fitting duration: TimeInterval,
        now: Date,
        windows: [FreeWindow],
        calendar: Calendar
    ) -> Date? {
        windows.upcoming(now: now, minimum: duration)
            .map(\.startAt)
            .filter { calendar.isDate($0, inSameDayAs: now) }
            .min()
    }
}

/// Below the divider. "Split" is absent on purpose: the app can split a time
/// block (Plan's repair deck), not a task.
enum MoveSecondaryAction: String, CaseIterable, Identifiable, Sendable {
    case unschedule
    case keepAsIs
    case waiting
    case paused
    case delete

    var id: String { rawValue }

    var title: String {
        switch self {
        case .unschedule: String(localized: "Unschedule")
        case .keepAsIs: String(localized: "Keep as is")
        case .waiting: TaskAvailability.waiting.displayName
        case .paused: TaskAvailability.paused.displayName
        case .delete: String(localized: "Delete")
        }
    }

    var systemImage: String {
        switch self {
        case .unschedule: "calendar.badge.minus"
        case .keepAsIs: "equal.circle"
        case .waiting: "hourglass"
        case .paused: "pause.circle"
        case .delete: "trash"
        }
    }

    func receiptText(count: Int = 1) -> String {
        switch self {
        case .unschedule: count == 1 ? String(localized: "Task unscheduled") : String(localized: "\(count) tasks unscheduled")
        case .keepAsIs: String(localized: "No change")
        case .waiting: count == 1 ? String(localized: "Marked waiting") : String(localized: "\(count) tasks marked waiting")
        case .paused: count == 1 ? String(localized: "Task paused") : String(localized: "\(count) tasks paused")
        case .delete: count == 1 ? String(localized: "Task deleted") : String(localized: "\(count) tasks deleted")
        }
    }

    /// Whether running it would alter this task at all. A deadline that has
    /// arrived keeps a task on today's lists, so Unschedule clears that too.
    func changes(_ task: MovableTask, now: Date, calendar: Calendar) -> Bool {
        switch self {
        case .unschedule:
            task.day(calendar: calendar) != nil
                || TaskMoveRule(now: now, calendar: calendar).hasArrived(task.state.dueDate)
        case .keepAsIs: false
        case .waiting: task.planning.availability != .waiting
        case .paused: task.planning.availability != .paused
        case .delete: task.planning.unscheduledDisposition != .deleted
        }
    }
}
