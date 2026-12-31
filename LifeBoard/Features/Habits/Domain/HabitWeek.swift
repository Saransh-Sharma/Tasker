import Foundation
import LifeBoardDomain

extension Calendar {
    /// The week a habit goal counts in: the one chosen under "Week starts on",
    /// not the device's.
    static func habitWeek(weekStartsOn: Weekday, using base: Calendar = .current) -> Calendar {
        var calendar = base
        calendar.firstWeekday = weekStartsOn.number
        return calendar
    }
}
