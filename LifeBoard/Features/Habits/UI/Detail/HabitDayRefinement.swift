import Foundation
import LifeBoardDomain

/// The streak rule's days over the board's. The board guesses covers from the
/// length of the streak; the rule knows which gaps one took, which days nobody
/// was asked about, and which were small.
struct HabitDayRefinement {
    let streak: HabitStreakReading?
    let timeOff: HabitResiliencePolicy?
    let calendar: Calendar

    func refine(_ marks: [Date: HabitDayMarkKind]) -> [Date: HabitDayMarkKind] {
        guard streak != nil || timeOff != nil, marks.isEmpty == false else { return marks }
        let byDay = streak.map { Self.days(of: $0, last: marks.count, calendar: calendar) } ?? [:]
        return Dictionary(uniqueKeysWithValues: marks.map { date, mark in
            let isOff = timeOff?.isDayOff(PlanningDay(date: date, timeZone: calendar.timeZone, calendar: calendar)) ?? false
            return (date, Self.refined(mark, streak: byDay[calendar.startOfDay(for: date)], isOff: isOff))
        })
    }

    /// The board says what was logged, and the streak rule says how every other
    /// day counted, as "How streaks work" shows it. A reading that is one log
    /// behind never hides that log.
    static func refined(_ mark: HabitDayMarkKind, streak: HabitDayMarkKind?, isOff: Bool) -> HabitDayMarkKind {
        switch mark {
        case .done, .small:
            return streak == .small ? .small : mark
        case .openToday:
            return isOff ? .dayOff : mark
        case .notLogged, .covered, .dayOff:
            if isOff { return .dayOff }
            guard let streak else { return mark }
            switch streak {
            case .covered, .notLogged, .dayOff, .notStarted: return streak
            case .done, .small, .openToday, .future: return mark
            }
        case .future, .notStarted:
            return mark
        }
    }

    static func days(of streak: HabitStreakReading, last count: Int, calendar: Calendar) -> [Date: HabitDayMarkKind] {
        Dictionary(streak.run.marks(last: count, endingOn: streak.today).map {
            (calendar.startOfDay(for: streak.date(of: $0.number)), $0.mark)
        }) { first, _ in first }
    }
}

extension HabitBoardRowPresentation {
    /// This row with every day as the streak rule judged it.
    func reading(_ streak: HabitStreakReading?, today: Date, calendar: Calendar) -> HabitBoardRowPresentation {
        guard let streak, let first = cells.first?.date else { return self }
        let span = (calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: today)).day ?? 0) + 1
        let days = HabitDayRefinement.days(of: streak, last: max(span, 0), calendar: calendar)
        let judged = cells.map { cell -> HabitBoardCell in
            let mark = cell.markKind(now: today, calendar: calendar)
            let refined = HabitDayRefinement.refined(mark, streak: days[calendar.startOfDay(for: cell.date)], isOff: false)
            guard refined != mark, let state = HabitBoardCellState(rule: refined) else { return cell }
            return HabitBoardCell(date: cell.date, state: state, isToday: cell.isToday, isWeekend: cell.isWeekend)
        }
        return HabitBoardRowPresentation(
            habitID: habitID, title: title, iconSymbolName: iconSymbolName, accentHex: accentHex, colorFamily: colorFamily,
            currentStreak: currentStreak, bestStreak: bestStreak, cells: judged, metrics: metrics
        )
    }
}

private extension HabitBoardCellState {
    /// Nil for a logged day: the board already drew it.
    init?(rule mark: HabitDayMarkKind) {
        switch mark {
        case .covered: self = .bridge(kind: .single, source: .covered)
        case .dayOff: self = .bridge(kind: .single, source: .notScheduled)
        case .notLogged: self = .missed
        case .notStarted: self = .future
        case .done, .small, .openToday, .future: return nil
        }
    }
}
