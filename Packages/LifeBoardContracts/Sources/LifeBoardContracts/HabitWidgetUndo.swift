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
        var undo = HabitAmountActionCommand(
            habitID: tap.habitID, kind: kind, delta: -tap.delta, createdAt: date, undoes: tap.commandID
        )
        undo.originalTapDate = tap.logDate
        return undo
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
    static func tap(
        _ command: HabitAmountActionCommand,
        queueURL: URL? = AppGroupConstants.habitAmountActionQueueURL,
        undoURL: URL? = AppGroupConstants.habitWidgetUndoURL
    ) {
        guard let queueURL, let undoURL else { return }
        enqueueWidgetAction(queueURL: queueURL, undoURL: undoURL) { _ in command }
    }

    /// Queue the inverse only for the tap shown by the widget. Leave the
    /// original in place because the app may already be applying it.
    static func undoLastTap(
        now: Date = Date(), matching expectedID: UUID? = nil,
        queueURL: URL? = AppGroupConstants.habitAmountActionQueueURL,
        undoURL: URL? = AppGroupConstants.habitWidgetUndoURL
    ) {
        guard let queueURL, let undoURL, let expectedID else { return }
        enqueueWidgetAction(queueURL: queueURL, undoURL: undoURL) { url in
            guard let undo = HabitWidgetUndo.load(from: url), undo.tap.commandID == expectedID,
                  undo.isOffered(at: now) else { return nil }
            return undo.inverse(at: now)
        }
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

/// Only explicit positive, single-check habits can be bound to a control.
/// An old snapshot with no privacy classification is not eligible.
public enum HabitKeyAction: Equatable, Sendable {
    public static let kind = "com.lifeboard.control.habit"

    case log(Date)
    case undo(UUID)

    /// A tap on yesterday's control must never become a new log. A second
    /// tap while the system is still redrawing cannot become an Undo.
    public var token: String {
        switch self {
        case .log(let revision): "log.\(revision.timeIntervalSinceReferenceDate)"
        case .undo(let id): "undo.\(id.uuidString)"
        }
    }
}

public extension TaskListWidgetHabitSnapshot {
    func keyChoices(at now: Date, calendar: Calendar = .current) -> [TaskListWidgetHabitPrimary] {
        guard calendar.isDate(date, inSameDayAs: now), calendar.isDate(updatedAt, inSameDayAs: now),
              updatedAt <= now else { return [] }
        return (today ?? []).filter {
            $0.isQuitHabit == false && $0.targetValue == nil && $0.targetIsTimed != true
                && [.due, .overdue, .completedToday].contains($0.todayState)
        }
    }

    func keyAction(
        for id: UUID, undo: HabitWidgetUndo?, at now: Date, calendar: Calendar = .current
    ) -> HabitKeyAction? {
        guard let item = keyChoices(at: now, calendar: calendar).first(where: { $0.habitID == id }) else { return nil }
        if item.todayState != .completedToday { return .log(updatedAt) }
        guard let undo, undo.tap.habitID == id, undo.tap.kind == .complete, undo.isOffered(at: now),
              calendar.isDate(undo.tap.createdAt, inSameDayAs: now) else { return nil }
        return .undo(undo.tap.commandID)
    }
}
