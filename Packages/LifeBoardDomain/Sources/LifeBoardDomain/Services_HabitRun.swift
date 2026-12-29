import Foundation

/// One day of a habit, as the streak rule sees it.
public enum HabitRunDay: Equatable, Sendable {
    case done
    /// The hard-day version: at least the minimum, less than the target.
    case small
    case notDone
    /// Skipped, paused, on vacation or not scheduled. It never counts either way.
    case off
    /// Still open. It neither extends nor ends a run.
    case pending
}

/// How the rule judged one day.
public struct HabitRunDayMark: Equatable, Hashable, Sendable {
    /// See `HabitRun.dayNumber`.
    public let number: Int
    public let mark: HabitDayMarkKind

    public init(number: Int, mark: HabitDayMarkKind) {
        self.number = number
        self.mark = mark
    }
}

/// Something that happened to a streak, on a day.
public struct HabitRunEvent: Equatable, Hashable, Sendable {
    public enum Kind: Equatable, Hashable, Sendable {
        /// The streak stopped at this length.
        case ended(at: Int)
        /// The old streak came back; the length includes the days since.
        case reconnected(at: Int)
        case coverUsed(left: Int)
        case coverEarned(left: Int)
    }

    /// See `HabitRun.dayNumber`. A weekly or monthly goal ends on the last day
    /// of the period that fell short.
    public let number: Int
    public let kind: Kind

    public init(number: Int, kind: Kind) {
        self.number = number
        self.kind = kind
    }
}

/// An ended streak that can still come back.
public struct HabitReconnectOffer: Equatable, Hashable, Sendable {
    public let previousStreak: Int
    /// Days in a row still to show up: 2, or 1 after the first day back.
    public let daysNeeded: Int

    public init(previousStreak: Int, daysNeeded: Int) {
        self.previousStreak = previousStreak
        self.daysNeeded = daysNeeded
    }
}

/// The one streak rule. Every surface that shows a run reads this result, so
/// the Board, Track, habit detail, Home and widgets cannot disagree.
///
/// - Full and small days count. Days off are ignored.
/// - A miss spends one of two cover days. Seven days shown up earn one back.
/// - With no cover left the run ends. Coming back within a week and showing up
///   on two scheduled days in a row reconnects it, at most once in 30 days.
/// - The length counts days shown up, never covered days.
public struct HabitRun: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        /// A continuous calendar day number. See `HabitRun.dayNumber`.
        public let number: Int
        public let day: HabitRunDay

        public init(number: Int, day: HabitRunDay) {
            self.number = number
            self.day = day
        }
    }

    public static let maximumCover = 2
    static let showUpsPerCover = 7
    static let reconnectWithinDays = 7
    static let reconnectEveryDays = 30
    static let showUpsToReconnect = 2

    public private(set) var current = 0
    public private(set) var best = 0
    public private(set) var shownUp = 0
    public private(set) var coversLeft = HabitRun.maximumCover
    /// Day numbers of misses a cover day absorbed.
    public private(set) var covered: Set<Int> = []
    /// Oldest first.
    public private(set) var events: [HabitRunEvent] = []
    /// False for quit habits and weekly or monthly goals, which have no covers.
    public private(set) var usesCover = true
    private var markByDay: [Int: HabitDayMarkKind] = [:]
    private var comeback: Comeback?

    /// Where an ended streak stands, for `reconnectOffer(on:)`.
    private struct Comeback: Equatable, Sendable {
        let streak: Int
        let gapStart: Int
        let daysBack: Int
        let gapIsShort: Bool
        let lastReconnect: Int?
        let settledThrough: Int
    }

    public init() {}

    /// The last `count` calendar days up to `day`, oldest first. A day with no
    /// record after the habit began was not scheduled, so it reads as a day off.
    public func marks(last count: Int = 30, endingOn day: Int) -> [HabitRunDayMark] {
        guard count > 0 else { return [] }
        let first = markByDay.keys.min() ?? Int.max
        return ((day - count + 1)...day).map { number in
            HabitRunDayMark(number: number, mark: number < first ? .notStarted : markByDay[number] ?? .dayOff)
        }
    }

    /// Whether an ended streak can still come back, seen from `day` (today).
    /// Nil once the week is over, or within 30 days of the last reconnection.
    public func reconnectOffer(on day: Int) -> HabitReconnectOffer? {
        guard let comeback else { return nil }
        // The earliest day that can still be shown up for.
        let next = max(day, comeback.settledThrough + 1)
        let needed = Self.showUpsToReconnect - comeback.daysBack
        let isInTime = comeback.daysBack == 0
            ? next - comeback.gapStart <= Self.reconnectWithinDays
            : comeback.gapIsShort
        guard isInTime else { return nil }
        if let last = comeback.lastReconnect, next + needed - 1 - last < Self.reconnectEveryDays { return nil }
        return HabitReconnectOffer(previousStreak: comeback.streak, daysNeeded: needed)
    }

    /// Consecutive for consecutive calendar days in every time zone.
    ///
    /// Subtracting two start-of-day dates is not: where clocks change at
    /// midnight (Santiago, Cairo, Beirut, the Azores) one day a year is 23
    /// hours long and the difference rounds down to zero.
    public static func dayNumber(for date: Date, calendar: Calendar) -> Int {
        calendar.ordinality(of: .day, in: .era, for: date) ?? 0
    }

    /// - Parameters:
    ///   - entries: oldest first.
    ///   - allowsCover: false for quit habits, where "days clean" is literal.
    public static func daily(_ entries: [Entry], allowsCover: Bool = true) -> HabitRun {
        var run = HabitRun()
        if allowsCover == false { run.coversLeft = 0 }
        run.usesCover = allowsCover
        var earned = 0
        var waiting = 0
        var gapStart = 0
        var daysBack = 0
        var gapIsShort = false
        var lastReconnect: Int?
        var settledThrough = 0

        for entry in entries {
            switch entry.day {
            case .off:
                run.markByDay[entry.number] = .dayOff
                settledThrough = entry.number
                continue
            case .pending:
                run.markByDay[entry.number] = .openToday
                continue
            case .done, .small:
                run.markByDay[entry.number] = entry.day == .small ? .small : .done
                run.shownUp += 1
                run.current += 1
                if allowsCover {
                    earned += 1
                    if earned == showUpsPerCover {
                        earned = 0
                        if run.coversLeft < maximumCover {
                            run.coversLeft += 1
                            run.events.append(.init(number: entry.number, kind: .coverEarned(left: run.coversLeft)))
                        }
                    }
                }
                if waiting > 0 {
                    daysBack += 1
                    if daysBack == 1 { gapIsShort = entry.number - gapStart <= reconnectWithinDays }
                    if daysBack == showUpsToReconnect {
                        let isAllowed = lastReconnect.map { entry.number - $0 >= reconnectEveryDays } ?? true
                        if gapIsShort, isAllowed {
                            run.current += waiting
                            lastReconnect = entry.number
                            run.events.append(.init(number: entry.number, kind: .reconnected(at: run.current)))
                        }
                        waiting = 0
                        daysBack = 0
                    }
                }
            case .notDone:
                if run.current > 0, run.coversLeft > 0, waiting == 0 {
                    run.coversLeft -= 1
                    run.covered.insert(entry.number)
                    run.markByDay[entry.number] = .covered
                    run.events.append(.init(number: entry.number, kind: .coverUsed(left: run.coversLeft)))
                } else {
                    run.markByDay[entry.number] = .notLogged
                    // One day back and gone again is still the same ending.
                    if run.current > 0, waiting == 0 {
                        run.events.append(.init(number: entry.number, kind: .ended(at: run.current)))
                    }
                    if allowsCover, run.current > 0, waiting == 0 {
                        waiting = run.current
                        gapStart = entry.number
                    }
                    run.current = 0
                    daysBack = 0
                }
            }
            settledThrough = entry.number
            run.best = max(run.best, run.current)
        }
        if waiting > 0 {
            run.comeback = Comeback(
                streak: waiting, gapStart: gapStart, daysBack: daysBack, gapIsShort: gapIsShort,
                lastReconnect: lastReconnect, settledThrough: settledThrough
            )
        }
        return run
    }

    /// One week (or month) of a habit with a goal of so many days in it.
    public struct Period: Equatable, Sendable {
        public let showUps: Int
        public let goal: Int
        /// The period's last day, so an ended streak can be dated.
        public let lastDay: Int?

        public init(showUps: Int, goal: Int, lastDay: Int? = nil) {
            self.showUps = showUps
            self.goal = goal
            self.lastDay = lastDay
        }
    }

    /// A habit with a goal of so many days per week (or month).
    ///
    /// Quiet days are not misses; only a finished period that fell short ends
    /// the run. The open period never does, and neither does a short first one.
    ///
    /// - Parameter days: the days behind the periods, only for `marks`.
    public static func periodic(_ periods: [Period], firstIsPartial: Bool, days: [Entry] = []) -> HabitRun {
        var run = HabitRun()
        run.coversLeft = 0
        run.usesCover = false
        for entry in days {
            // A quiet day is not a miss here.
            run.markByDay[entry.number] = entry.day == .notDone ? .dayOff : HabitDayMarkKind(run: entry.day)
        }
        for (index, period) in periods.enumerated() {
            run.shownUp += period.showUps
            let isOpen = index == periods.count - 1
            let isShortStart = index == 0 && firstIsPartial
            if period.showUps >= period.goal || isOpen || isShortStart {
                run.current += period.showUps
            } else {
                if run.current > 0, let lastDay = period.lastDay {
                    run.events.append(.init(number: lastDay, kind: .ended(at: run.current)))
                }
                run.current = 0
            }
            run.best = max(run.best, run.current)
        }
        return run
    }
}
