import Foundation
import LifeBoardContracts

/// What one day of a habit shows. The board, habit detail, Home and every other
/// surface draw a day from this value, so they cannot disagree about it.
public enum HabitDayMarkKind: String, CaseIterable, Hashable, Sendable {
    case done
    /// The small version: less than the target, and it counts.
    case small
    /// Not done, but a cover kept the streak.
    case covered
    /// Skipped, paused, on vacation or not scheduled.
    case dayOff
    case openToday
    case notLogged
    case future
    /// Before the habit existed. Nothing is drawn.
    case notStarted

    /// Where a day sits, seen from today.
    public enum Position: Hashable, Sendable {
        case past, today, future
    }

    /// The one rule. Every other initialiser feeds it.
    public init(
        logged: HabitDayState,
        isDue: Bool,
        position: Position,
        hasStarted: Bool = true,
        isCovered: Bool = false,
        isSmall: Bool = false
    ) {
        if position == .future || logged == .future {
            self = .future
            return
        }
        switch logged {
        case .success:
            self = isSmall ? .small : .done
        case .skipped:
            self = .dayOff
        case .failure:
            self = isCovered ? .covered : .notLogged
        case .none, .future:
            if hasStarted == false {
                self = .notStarted
            } else if isCovered {
                self = .covered
            } else if isDue {
                self = position == .today ? .openToday : .notLogged
            } else {
                self = .dayOff
            }
        }
    }

    /// The word beside the mark in a legend or a status.
    public var title: String {
        switch self {
        case .done: String(localized: "Done")
        case .small: String(localized: "Small")
        case .covered: String(localized: "Covered")
        case .dayOff: String(localized: "Day off")
        case .openToday: String(localized: "Open today")
        case .notLogged: String(localized: "Not logged")
        case .future: String(localized: "Upcoming")
        case .notStarted: String(localized: "Not started yet")
        }
    }

    /// What VoiceOver says for the day.
    public var accessibilityText: String {
        switch self {
        case .small: String(localized: "Small version, counts")
        case .covered: String(localized: "Covered, streak kept")
        case .done, .dayOff, .openToday, .notLogged, .future, .notStarted: title
        }
    }

    /// What a legend beside these days has to name, in its own order. A day
    /// still to come or before the habit needs no word.
    public static func legend(for days: [HabitDayMarkKind]) -> [HabitDayMarkKind] {
        allCases.filter { $0 != .future && $0 != .notStarted && days.contains($0) }
    }

    /// The person showed up, in full or small.
    public var isShownUp: Bool { self == .done || self == .small }

    /// The streak passes through this day without counting it.
    var isBridge: Bool { self == .covered || self == .dayOff }
}

// MARK: - From the day data that exists

public extension HabitDayMarkKind {
    /// The board draws the days before a habit began and the days after today
    /// with the same state; `isPast` tells them apart.
    init(board state: HabitBoardCellState, isPast: Bool, isSmall: Bool = false) {
        switch state {
        case .done:
            self.init(logged: .success, isDue: true, position: .past, isSmall: isSmall)
        case .missed:
            self.init(logged: .failure, isDue: true, position: .past)
        case .bridge(_, .covered):
            self.init(logged: .none, isDue: true, position: .past, isCovered: true)
        case .bridge(_, .skipped):
            self.init(logged: .skipped, isDue: true, position: .past)
        case .bridge(_, .notScheduled):
            self.init(logged: .none, isDue: false, position: .past)
        case .todayPending:
            self.init(logged: .none, isDue: true, position: .today)
        case .future:
            self.init(logged: .none, isDue: false, position: isPast ? .past : .future, hasStarted: false)
        }
    }

    /// The streak rule's own reading of a day.
    init(run day: HabitRunDay, isCovered: Bool = false) {
        switch day {
        case .done: self = .done
        case .small: self = .small
        case .notDone: self = isCovered ? .covered : .notLogged
        case .off: self = .dayOff
        case .pending: self = .openToday
        }
    }

    /// The saved widget format, which has no word for small, covered or not
    /// started. It stays as it is; this only reads it.
    init(widget state: TaskListWidgetHabitDayState, isToday: Bool) {
        let logged: HabitDayState = switch state {
        case .success: .success
        case .failure: .failure
        case .skipped: .skipped
        case .none: .none
        case .future: .future
        }
        self.init(logged: logged, isDue: true, position: isToday ? .today : .past)
    }
}

public extension HabitBoardCell {
    func markKind(isSmall: Bool = false, now: Date = Date(), calendar: Calendar = .current) -> HabitDayMarkKind {
        HabitDayMarkKind(board: state, isPast: date < calendar.startOfDay(for: now), isSmall: isSmall)
    }
}

// MARK: - The line

/// Which sides of a day the streak's line reaches.
public struct HabitDayLine: Equatable, Hashable, Sendable {
    public static let none = HabitDayLine(leading: false, trailing: false)

    public let leading: Bool
    public let trailing: Bool

    public init(leading: Bool, trailing: Bool) {
        self.leading = leading
        self.trailing = trailing
    }

    /// The line joins days shown up and passes through covered days and days
    /// off between them. A day not logged stops it.
    public static func lines(through kinds: [HabitDayMarkKind]) -> [HabitDayLine] {
        // joined[i]: the line crosses the gap between day i and day i + 1.
        var joined = [Bool](repeating: false, count: max(0, kinds.count - 1))
        var lastShownUp: Int?
        for (index, kind) in kinds.enumerated() {
            if kind.isShownUp {
                if let lastShownUp {
                    for gap in lastShownUp..<index { joined[gap] = true }
                }
                lastShownUp = index
            } else if kind.isBridge == false {
                lastShownUp = nil
            }
        }
        return kinds.indices.map { index in
            HabitDayLine(
                leading: index > 0 && joined[index - 1],
                trailing: index < joined.count && joined[index]
            )
        }
    }
}
