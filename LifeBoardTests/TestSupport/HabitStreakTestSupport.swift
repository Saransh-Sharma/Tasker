import Foundation
import LifeBoardDomain
@testable import LifeBoard

/// A streak read on Tuesday 29 December 2026, from days counted back from it.
enum HabitStreakFixture {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()
    static let now = Date(timeIntervalSince1970: 1_798_545_600)

    /// Done on every day from `count` days ago to yesterday unless named;
    /// today is open.
    static func reading(
        id: UUID = UUID(), count: Int, missed: Set<Int> = [], small: Set<Int> = [], off: Set<Int> = [],
        isQuit: Bool = false, daysLater: Int = 0
    ) -> HabitStreakReading {
        let today = HabitRun.dayNumber(for: now, calendar: calendar)
        var entries = (1...count).reversed().map { daysAgo in
            HabitRun.Entry(
                number: today - daysAgo,
                day: missed.contains(daysAgo) ? .notDone : small.contains(daysAgo) ? .small : off.contains(daysAgo) ? .off : .done
            )
        }
        entries.append(.init(number: today, day: .pending))
        return HabitStreakReading(
            habitID: id, title: "Read", isQuit: isQuit,
            run: HabitRun.daily(entries, allowsCover: isQuit == false),
            now: now.addingTimeInterval(Double(daysLater) * 86_400), calendar: calendar
        )
    }
}
