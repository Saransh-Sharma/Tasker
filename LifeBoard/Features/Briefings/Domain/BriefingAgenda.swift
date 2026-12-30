import Foundation
import LifeBoardContracts
import LifeBoardDomain

/// Picks a briefing's parts out of what the stores returned, by the rules the
/// morning notification, Home and the week's review already use.
enum BriefingAgenda {
    /// Timed work and events on `day` from `moment` on, earliest first: the
    /// starts the morning notification takes its "first at" from, with titles.
    static func timed(
        tasks: [PlanningTaskSummary],
        events: [CalendarCommitment],
        on day: Date,
        from moment: Date,
        calendar: Calendar
    ) -> [BriefingItem] {
        let work = TodaysOpenTasks.all(in: tasks, on: day, calendar: calendar).compactMap { task -> BriefingItem? in
            // A start at midnight is a day, not a time.
            guard let start = task.scheduledStartAt,
                  TaskScheduleNormalizer.isDateOnly(start, calendar: calendar) == false else { return nil }
            return item(task, startAt: start)
        }
        let booked = events
            // Timed events the person has not turned down.
            .filter { MorningPlanReader.starts(of: [$0]).isEmpty == false }
            .map {
                BriefingItem(name: BriefingName(kind: .event, title: $0.title), startAt: $0.startAt, opens: BriefingDoor.day)
            }
        return (work + booked)
            .filter { item in
                item.startAt.map { $0 >= moment && calendar.isDate($0, inSameDayAs: day) } == true
            }
            .sorted { lhs, rhs in
                let left = lhs.startAt ?? .distantFuture, right = rhs.startAt ?? .distantFuture
                return left == right ? lhs.name.title < rhs.name.title : left < right
            }
    }

    /// The task Home's Now card would offer.
    static func lead(
        in tasks: [PlanningTaskSummary], now: Date, calendar: Calendar, defaults: UserDefaults = .standard
    ) -> BriefingItem? {
        let pool = NowTaskPool.today(in: tasks, now: now, calendar: calendar, defaults: defaults)
        return NowSelector.leadTask(in: pool.ready, calendar: calendar).map {
            BriefingItem(name: BriefingName(kind: .task, title: $0.title), startAt: nil, opens: BriefingDoor.task($0.id))
        }
    }

    /// The longest streak among today's habits, from the length Home's badge
    /// starts at. A quit habit is counted nowhere and named nowhere: its name
    /// can say what the person is quitting.
    static func bestStreak(
        in habits: [HabitOccurrenceSummary], on day: Date, calendar: Calendar
    ) -> BriefingContent.Streak? {
        let best = habits
            .filter { DayHabitTallyReader.tally([$0], on: day, calendar: calendar).due > 0 }
            .filter { HomeHabitCopy.showsStreakBadge(kind: .buildCheckIn, streak: $0.currentStreak) }
            .min { lhs, rhs in
                lhs.currentStreak == rhs.currentStreak ? lhs.title < rhs.title : lhs.currentStreak > rhs.currentStreak
            }
        return best.map { .init(name: BriefingName(kind: .habit, title: $0.title), days: $0.currentStreak) }
    }

    private static func item(_ task: PlanningTaskSummary, startAt: Date?) -> BriefingItem {
        BriefingItem(name: BriefingName(kind: .task, title: task.title), startAt: startAt, opens: BriefingDoor.task(task.id))
    }
}

extension MorningBriefingInput {
    init(
        tasks: [PlanningTaskSummary],
        events: [CalendarCommitment],
        habits: [HabitOccurrenceSummary],
        now: Date,
        calendar: Calendar,
        defaults: UserDefaults = .standard
    ) {
        let planned = TodaysOpenTasks.all(in: tasks, on: now, calendar: calendar)
        self.init(
            now: now,
            plannedCount: planned.count,
            estimate: SlippingDay.work(in: planned),
            agenda: BriefingAgenda.timed(tasks: tasks, events: events, on: now, from: now, calendar: calendar),
            lead: BriefingAgenda.lead(in: tasks, now: now, calendar: calendar, defaults: defaults),
            habitCount: DayHabitTallyReader.tally(habits, on: now, calendar: calendar).due,
            bestStreak: BriefingAgenda.bestStreak(in: habits, on: now, calendar: calendar),
            fromEarlier: FromEarlier.count(tasks, now: now, calendar: calendar)
        )
    }
}

extension NowBriefingInput.FocusProgress {
    /// The Now card's words for a session, without the session: it can hold a
    /// reflection.
    init(_ session: FocusSessionV2, hasEnded: Bool, now: Date) {
        if hasEnded {
            self = .ended(session.focusedTimeText)
        } else if session.state == .paused {
            self = .paused
        } else {
            let focused = session.focusedDuration(at: now)
            self = session.targetDuration > 0
                ? .minutesLeft(max(0, Int(((session.targetDuration - focused) / 60).rounded(.up))))
                : .minutesDone(Int((focused / 60).rounded()))
        }
    }
}

extension WeekBriefingInput {
    /// The review's own lines. Mood is one of them and is not read out.
    /// - Parameter goals: the days a week asks of each habit that may be named.
    init(
        facts: WeeklyReviewFacts,
        goals: [UUID: Int?],
        movedToNextWeek: Int,
        weekStart: Date,
        calendar: Calendar
    ) {
        let lines = WeeklyReflectionLines.lines(for: facts.records, calendar: calendar)
        let days = Dictionary(facts.records.habits.map { ($0.id, $0.daysDone) }, uniquingKeysWith: max)
        let habits = (lines.first { $0.kind == .habits }?.records ?? []).compactMap { record -> BriefingContent.HabitWeek? in
            guard let goal = goals[record.id], let done = days[record.id] else { return nil }
            return .init(name: BriefingName(kind: .habit, title: record.title), daysDone: done, goal: goal)
        }
        self.init(
            weekStart: weekStart,
            finishedCount: lines.first { $0.kind == .finished }?.records.count ?? 0,
            openCount: facts.unfinished.count,
            focus: lines.first { $0.kind == .focus }?.fact,
            habits: habits.sorted { $0.daysDone == $1.daysDone ? $0.name.title < $1.name.title : $0.daysDone > $1.daysDone },
            movedToNextWeek: movedToNextWeek
        )
    }

    /// The days a week asks for: its goal, or the days its schedule names.
    /// `nil` when neither gives a number of days.
    static func goal(of habit: HabitLibraryRow) -> Int? {
        if let goal = HabitPeriodGoal(habit.targetConfig) { return goal.period == .week ? goal.count : nil }
        switch habit.cadence {
        case .daily: return 7
        case .weekly(let days, _, _): return days.isEmpty ? nil : Set(days).count
        case .interval: return nil
        }
    }
}

extension CatchUpBriefingInput {
    init(tasks: [PlanningTaskSummary], streaks: [HabitStreakReading], daysAway: Int?, now: Date, calendar: Calendar) {
        // The card's own list, and its own pick of the habit to name.
        let older = WelcomeBackPolicy.olderTasks(in: tasks, now: now, calendar: calendar)
        let line = WelcomeBackHabitLine.text(in: streaks)
        let named = line == nil ? nil : streaks.first { WelcomeBackHabitLine.text(in: [$0]) == line }
        self.init(
            now: now,
            daysAway: daysAway,
            olderCount: older.count,
            oldestDays: WelcomeBackPolicy.oldestDays(in: older, now: now, calendar: calendar),
            reconnect: named.flatMap { reading in
                reading.reconnectOffer.map {
                    Reconnect(habitID: reading.habitID, name: BriefingName(kind: .habit, title: reading.title), offer: $0)
                }
            },
            plannedToday: TodaysOpenTasks.all(in: tasks, on: now, calendar: calendar).count
        )
    }
}
