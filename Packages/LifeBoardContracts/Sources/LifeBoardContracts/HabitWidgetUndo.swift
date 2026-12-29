import Foundation

/// One day of a habit as the app draws it (`HabitDayMarkKind`, same names).
/// The older `TaskListWidgetHabitDayState` has no word for small, covered or
/// not started.
public enum TaskListWidgetHabitDayMark: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case done
    case small
    case covered
    case dayOff
    case openToday
    case notLogged
    case future
    case notStarted
}

public extension TaskListWidgetHabitDay {
    /// The mark to draw, worked out from the older state when a snapshot has none.
    func shownMark(isToday: Bool) -> TaskListWidgetHabitDayMark {
        if let mark { return mark }
        switch state {
        case .success: return .done
        case .failure: return .notLogged
        case .skipped: return .dayOff
        case .none: return isToday ? .openToday : .notLogged
        case .future: return .future
        }
    }
}

public extension TaskListWidgetHabitPrimary {
    var todayMark: TaskListWidgetHabitDayMark {
        switch todayState {
        case .completedToday:
            guard let targetValue, let currentAmount else { return .done }
            return currentAmount < targetValue ? .small : .done
        case .skippedToday: return .dayOff
        case .lapsedToday: return .notLogged
        case .due, .overdue, .tracking, .empty: return .openToday
        }
    }

    /// A name a locked screen may show. Nil for a habit someone is quitting.
    var lockScreenName: String? { isQuitHabit == true ? nil : title }
}

/// The last habit tap on a widget, while it can still be taken back there. The
/// tap itself may already have been applied by the app.
public struct HabitWidgetUndo: Codable, Equatable, Sendable {
    public static let lifetime: TimeInterval = 5 * 60

    public let tap: HabitAmountActionCommand
    public var expiresAt: Date { tap.createdAt.addingTimeInterval(Self.lifetime) }

    public init(tap: HabitAmountActionCommand) { self.tap = tap }

    public func isOffered(at date: Date) -> Bool { date >= tap.createdAt && date < expiresAt }

    /// The tap that puts the ring back.
    public func inverse(at date: Date) -> HabitAmountActionCommand {
        let kind: HabitAmountActionCommand.Kind = switch tap.kind {
        case .step: .step
        case .complete, .abstain: .reset
        case .reset: .complete
        }
        return HabitAmountActionCommand(
            habitID: tap.habitID, kind: kind, delta: -tap.delta, createdAt: date, undoes: tap.commandID
        )
    }

    public static func load(from url: URL? = AppGroupConstants.habitWidgetUndoURL) -> HabitWidgetUndo? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(HabitWidgetUndo.self, from: data)
    }

    public func save(to url: URL? = AppGroupConstants.habitWidgetUndoURL) {
        guard let url, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public static func clear(at url: URL? = AppGroupConstants.habitWidgetUndoURL) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

public extension HabitAmountActionQueue {
    /// Queues a widget tap and offers its Undo.
    static func tap(_ command: HabitAmountActionCommand) {
        guard append(command) else { return }
        HabitWidgetUndo(tap: command).save()
    }

    /// Queues the opposite of the last tap, once, while Undo is offered. Never
    /// removes the tap: the app may be applying it at this moment.
    static func undoLastTap(now: Date = Date()) {
        guard let undo = HabitWidgetUndo.load(), undo.isOffered(at: now), append(undo.inverse(at: now)) else { return }
        HabitWidgetUndo.clear()
    }
}

/// What the Habits widget shows and when: now, and again without Undo once its
/// time has passed.
public enum HabitWidgetTimeline {
    public struct Moment: Equatable, Sendable {
        public let date: Date
        public let undo: HabitWidgetUndo?
    }

    public static func moments(now: Date, undo: HabitWidgetUndo?) -> [Moment] {
        guard let undo, undo.isOffered(at: now) else { return [Moment(date: now, undo: nil)] }
        return [Moment(date: now, undo: undo), Moment(date: undo.expiresAt, undo: nil)]
    }
}
