import Foundation
import LifeBoardContracts
import LifeBoardDomain
@testable import LifeBoard

/// The plan's own examples, on Tuesday 30 December 2025.
enum BriefingFixture {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    static func at(_ hour: Int, _ minute: Int = 0, day: Int = 30) -> Date {
        calendar.date(from: DateComponents(year: 2025, month: 12, day: day, hour: hour, minute: minute))!
    }

    static func item(_ kind: BriefingName.Kind, _ title: String, at start: Date?) -> BriefingItem {
        BriefingItem(
            name: BriefingName(kind: kind, title: title), startAt: start,
            opens: kind == .task ? BriefingDoor.task(UUID()) : BriefingDoor.day
        )
    }

    static func habit(_ title: String) -> BriefingName { BriefingName(kind: .habit, title: title) }

    static var morning: MorningBriefingInput {
        MorningBriefingInput(
            now: at(8),
            plannedCount: 4,
            estimate: 320 * 60,
            agenda: [item(.task, "Write proposal", at: at(9)), item(.event, "Design review", at: at(10, 30))],
            habitCount: 3,
            bestStreak: .init(name: habit("Read"), days: 12),
            fromEarlier: 2
        )
    }

    static var night: NightBriefingInput {
        NightBriefingInput(
            day: at(0),
            tasks: DayCloseTaskFacts(done: 5, left: 2, moved: 2),
            movedToTomorrow: 2,
            focusMinutes: 100,
            habits: DayHabitTally(kept: 2, due: 3),
            tomorrowStartsAt: at(9, day: 31)
        )
    }

    static var now: NowBriefingInput {
        NowBriefingInput(
            now: at(14, 20),
            choice: .task(NowSelector.TaskItem(id: UUID(), title: "Draft update")),
            taskMinutes: 25,
            agenda: [item(.event, "Dentist", at: at(15))],
            freeUntil: at(14, 50)
        )
    }

    static var week: WeekBriefingInput {
        WeekBriefingInput(
            weekStart: at(0, day: 22),
            finishedCount: 14,
            openCount: 6,
            focus: "9 hr, 20 min",
            habits: [
                .init(name: habit("Read"), daysDone: 5, goal: 7),
                .init(name: habit("Walk"), daysDone: 2, goal: 3)
            ],
            movedToNextWeek: 4
        )
    }

    static var catchUp: CatchUpBriefingInput {
        CatchUpBriefingInput(
            now: at(8),
            daysAway: 5,
            olderCount: 4,
            oldestDays: 9,
            reconnect: .init(
                habitID: UUID(), name: habit("Read"), offer: HabitReconnectOffer(previousStreak: 14, daysNeeded: 2)
            ),
            plannedToday: 2
        )
    }

    static var all: [Briefing] {
        [
            BriefingBuilder.morning(morning, calendar: calendar),
            BriefingBuilder.night(night, calendar: calendar),
            BriefingBuilder.now(now, calendar: calendar),
            BriefingBuilder.week(week, calendar: calendar),
            BriefingBuilder.catchUp(catchUp, calendar: calendar)
        ]
    }
}
