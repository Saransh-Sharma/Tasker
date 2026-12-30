import Foundation
import LifeBoardContracts
import LifeBoardDomain
import LifeBoardUI

/// The one line under the Now card's title.
enum HomeNowFact {
    /// The fact at this minute; `date` moves while the card is on screen.
    static func text(
        for now: HomeNow,
        tasks: [PlanningTaskSummary],
        at date: Date,
        calendar: Calendar = .current
    ) -> String? {
        switch now.choice {
        case .focusRunning:
            guard let session = now.session else { return nil }
            if session.state == .paused { return String(localized: "Paused") }
            let focused = session.focusedDuration(at: date)
            // Open-ended focus has no end to count down to.
            guard session.targetDuration > 0 else { return LifeBoardDuration.text(seconds: focused) }
            let left = Int(((session.targetDuration - focused) / 60).rounded(.up))
            return String(localized: "\(max(0, left)) min left")
        case .focusEnded:
            return now.session?.focusedTimeText
        case .event(let event):
            if event.startAt <= date {
                return String(localized: "Until \(event.endAt.formatted(date: .omitted, time: .shortened))")
            }
            let start = event.startAt.formatted(date: .omitted, time: .shortened)
            let minutes = Int((event.startAt.timeIntervalSince(date) / 60).rounded(.up))
            return String(localized: "\(start) · in \(minutes) min")
        case .task:
            return text(for: now.hero, tasks: tasks, now: date, calendar: calendar)
        case .dose, .routine, .nothingPlanned, .allDone:
            return now.hero.detail
        }
    }

    /// A task says how long it takes and when it is due. Everything else keeps
    /// the fact its hero already carries.
    static func text(
        for hero: AdaptiveHeroSnapshot?,
        tasks: [PlanningTaskSummary],
        now: Date,
        calendar: Calendar = .current
    ) -> String? {
        guard let hero else { return nil }
        switch hero.priority {
        case .urgentPlannedWork, .generalFocus:
            if let task = tasks.first(where: { $0.id == hero.sourceID }) {
                // A first capture can be offered early. Confirm its saved
                // clock time here so starting early is an informed choice.
                if let start = task.scheduledStartAt ?? task.dueDate, start > now,
                   !calendar.isDate(start, inSameDayAs: now), start != calendar.startOfDay(for: start) {
                    return InterpretationChip.whenLabel(start, isAllDay: false, now: now, calendar: calendar)
                }
                if let fact = RowFact.text(for: task, now: now, calendar: calendar) { return fact }
            }
            if hero.priority == .urgentPlannedWork { return String(localized: "Must do") }
            // "Saved to continue" is a fact; a ranking reason ("Due soon.") is not.
            return hero.id.hasPrefix("continue:") ? hero.detail : nil
        case .activeFocus, .safetySensitiveCare, .fixedCommitment, .timedRoutine, .recovery:
            return hero.detail
        }
    }
}
