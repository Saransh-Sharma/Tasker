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

    public private(set) var current = 0
    public private(set) var best = 0
    public private(set) var shownUp = 0
    public private(set) var coversLeft = HabitRun.maximumCover
    /// Day numbers of misses a cover day absorbed.
    public private(set) var covered: Set<Int> = []

    public init() {}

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
        var earned = 0
        var waiting = 0
        var gapStart = 0
        var daysBack = 0
        var gapIsShort = false
        var lastReconnect: Int?

        for entry in entries {
            switch entry.day {
            case .off, .pending:
                continue
            case .done, .small:
                run.shownUp += 1
                run.current += 1
                if allowsCover {
                    earned += 1
                    if earned == showUpsPerCover {
                        earned = 0
                        run.coversLeft = min(maximumCover, run.coversLeft + 1)
                    }
                }
                if waiting > 0 {
                    daysBack += 1
                    if daysBack == 1 { gapIsShort = entry.number - gapStart <= reconnectWithinDays }
                    if daysBack == 2 {
                        let isAllowed = lastReconnect.map { entry.number - $0 >= reconnectEveryDays } ?? true
                        if gapIsShort, isAllowed {
                            run.current += waiting
                            lastReconnect = entry.number
                        }
                        waiting = 0
                        daysBack = 0
                    }
                }
            case .notDone:
                if run.current > 0, run.coversLeft > 0, waiting == 0 {
                    run.coversLeft -= 1
                    run.covered.insert(entry.number)
                } else {
                    if allowsCover, run.current > 0, waiting == 0 {
                        waiting = run.current
                        gapStart = entry.number
                    }
                    run.current = 0
                    daysBack = 0
                }
            }
            run.best = max(run.best, run.current)
        }
        return run
    }

    /// One week (or month) of a habit with a goal of so many days in it.
    public struct Period: Equatable, Sendable {
        public let showUps: Int
        public let goal: Int

        public init(showUps: Int, goal: Int) {
            self.showUps = showUps
            self.goal = goal
        }
    }

    /// A habit with a goal of so many days per week (or month).
    ///
    /// Quiet days are not misses; only a finished period that fell short ends
    /// the run. The open period never does, and neither does a short first one.
    public static func periodic(_ periods: [Period], firstIsPartial: Bool) -> HabitRun {
        var run = HabitRun()
        run.coversLeft = 0
        for (index, period) in periods.enumerated() {
            run.shownUp += period.showUps
            let isOpen = index == periods.count - 1
            let isShortStart = index == 0 && firstIsPartial
            if period.showUps >= period.goal || isOpen || isShortStart {
                run.current += period.showUps
            } else {
                run.current = 0
            }
            run.best = max(run.best, run.current)
        }
        return run
    }
}
