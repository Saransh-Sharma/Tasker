import Foundation
import LifeBoardDomain

extension HabitResiliencePolicy {
    /// Whether `day` is a planned day off, by its date alone.
    ///
    /// A stored day also names the time zone it was picked in. The 24th is the
    /// 24th wherever the person wakes up, so the zone is not compared; days
    /// stored before this rule match as they are.
    func isDayOff(_ day: PlanningDay) -> Bool {
        offDays.contains { $0.isSameDate(as: day) }
            || vacationRanges.contains { $0.startDay.dateOrder <= day.dateOrder && day.dateOrder <= $0.endDay.dateOrder }
    }
}

private extension PlanningDay {
    /// Year, month and day as one sortable number.
    var dateOrder: Int { (year * 100 + month) * 100 + day }

    func isSameDate(as other: PlanningDay) -> Bool { dateOrder == other.dateOrder }
}
