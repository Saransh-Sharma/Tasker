import Foundation
import LifeBoardContracts
import LifeBoardDomain

// What each briefing is built from: counts, times, and titles that arrive only
// as a `BriefingName`. No field here can hold journal text, a note, a
// medicine's name or a tracker's, so no builder can say one.

struct MorningBriefingInput: Equatable, Sendable {
    /// The moment it is read.
    var now: Date
    var plannedCount = 0
    var estimate: TimeInterval = 0
    /// Timed work and events still ahead today, earliest first.
    var agenda: [BriefingItem] = []
    /// The task Home would start with, for a day without times.
    var lead: BriefingItem?
    /// Habits due today.
    var habitCount = 0
    var bestStreak: BriefingContent.Streak?
    var fromEarlier = 0
}

struct NightBriefingInput: Equatable, Sendable {
    /// The day being closed.
    var day: Date
    /// `Close the day`'s own counts.
    var tasks = DayCloseTaskFacts()
    /// How many of `tasks.moved` are on tomorrow's list.
    var movedToTomorrow = 0
    var focusMinutes: Int?
    var habits: DayHabitTally?
    var tomorrowStartsAt: Date?
}

struct NowBriefingInput: Equatable, Sendable {
    enum FocusProgress: Equatable, Sendable {
        case minutesLeft(Int)
        /// No end to count down to.
        case minutesDone(Int)
        case paused
        /// "30 min", once the planned time is used.
        case ended(String)
    }

    var now: Date
    /// What Home's Now card shows.
    var choice: NowSelector.Choice
    /// The running session's task.
    var focusTitle: String?
    var focus: FocusProgress?
    /// The chosen task's estimate.
    var taskMinutes: Int?
    /// Doses due at the same time as the chosen one.
    var doseCount = 1
    /// Timed work and events after now, earliest first.
    var agenda: [BriefingItem] = []
    /// When the next booked time starts; `nil` when now is booked.
    var freeUntil: Date?
    var ready: [PlanningTaskSummary] = []
    var held: [PlanningTaskSummary] = []
    var calendarFailed = false
    var events: [NowSelector.Event] = []
}

struct WeekBriefingInput: Equatable, Sendable {
    /// The first day of the week looked back at.
    var weekStart: Date
    var finishedCount = 0
    var openCount = 0
    /// "9 hr, 20 min", as the week's own Focus line writes it.
    var focus: String?
    /// Most days first.
    var habits: [BriefingContent.HabitWeek] = []
    var movedToNextWeek = 0
}

struct CatchUpBriefingInput: Equatable, Sendable {
    struct Reconnect: Equatable, Sendable {
        let habitID: UUID
        let name: BriefingName
        let offer: HabitReconnectOffer
    }

    var now: Date
    /// `nil` when it is not known.
    var daysAway: Int?
    var olderCount = 0
    var oldestDays: Int?
    var reconnect: Reconnect?
    var plannedToday = 0
}
