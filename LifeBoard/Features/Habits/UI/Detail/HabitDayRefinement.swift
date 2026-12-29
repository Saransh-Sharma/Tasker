import Foundation
import LifeBoardDomain

/// What the board's reading of a day cannot know: which earlier days were
/// small, which gaps a cover took, and the days planned off.
struct HabitDayRefinement {
    let streak: HabitStreakReading?
    let timeOff: HabitResiliencePolicy?
    let calendar: Calendar

    func refine(_ marks: [Date: HabitDayMarkKind]) -> [Date: HabitDayMarkKind] {
        guard streak != nil || timeOff != nil, marks.isEmpty == false else { return marks }
        let byDay = streakMarks(count: marks.count)
        return Dictionary(uniqueKeysWithValues: marks.map { date, mark in
            let isOff = timeOff?.isDayOff(PlanningDay(date: date, timeZone: calendar.timeZone, calendar: calendar)) ?? false
            return (date, Self.refined(mark, streak: byDay[calendar.startOfDay(for: date)], isOff: isOff))
        })
    }

    /// The board says what was logged; the streak only says which kind it was.
    /// So a reading that is one log behind never hides that log.
    static func refined(_ mark: HabitDayMarkKind, streak: HabitDayMarkKind?, isOff: Bool) -> HabitDayMarkKind {
        switch mark {
        case .done, .small:
            return streak == .small ? .small : mark
        case .notLogged, .covered, .openToday:
            if isOff { return .dayOff }
            guard mark != .openToday, let streak, streak == .covered || streak == .notLogged else { return mark }
            return streak
        case .dayOff, .future, .notStarted:
            return mark
        }
    }

    private func streakMarks(count: Int) -> [Date: HabitDayMarkKind] {
        guard let streak else { return [:] }
        return Dictionary(streak.run.marks(last: count, endingOn: streak.today).map {
            (calendar.startOfDay(for: streak.date(of: $0.number)), $0.mark)
        }) { first, _ in first }
    }
}
