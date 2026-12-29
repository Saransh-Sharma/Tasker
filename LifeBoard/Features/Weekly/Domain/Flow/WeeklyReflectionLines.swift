import Foundation
import LifeBoardDomain
import LifeBoardUI

/// What a week holds, as the records themselves.
struct WeeklyRecords: Equatable, Sendable {
    struct Finished: Equatable, Sendable {
        let taskID: UUID
        let title: String
        let at: Date
    }

    struct Habit: Equatable, Sendable {
        let id: UUID
        let title: String
        let daysDone: Int
    }

    struct Focus: Equatable, Sendable {
        let id: UUID
        let at: Date
        let duration: TimeInterval
    }

    struct Mood: Equatable, Sendable {
        let id: UUID
        let day: Date
        let mood: JournalMood
    }

    var finished: [Finished] = []
    var habits: [Habit] = []
    var focus: [Focus] = []
    var moods: [Mood] = []

    var isEmpty: Bool { finished.isEmpty && habits.isEmpty && focus.isEmpty && moods.isEmpty }
}

/// One line of the week: "Finished · 14", and the fourteen behind it.
///
/// The fact is counted from `records`, so a line cannot say more than it can
/// show. It never names a cause, and never sums up how a week felt: each mood
/// is only repeated on the day it was recorded.
struct WeeklyReflectionLine: Identifiable, Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case finished
        case habits
        case focus
        case mood

        var title: String {
            switch self {
            case .finished: String(localized: "Finished")
            case .habits: String(localized: "Habits")
            case .focus: String(localized: "Focus")
            case .mood: String(localized: "Mood")
            }
        }
    }

    struct Record: Identifiable, Equatable, Sendable {
        let id: UUID
        let title: String
        let detail: String?
        /// Set when the record is a task that can be opened.
        var taskID: UUID?
    }

    let kind: Kind
    let fact: String
    let records: [Record]

    var id: Kind { kind }
}

enum WeeklyReflectionLines {
    /// A line with nothing behind it is left out rather than drawn as zero.
    static func lines(for week: WeeklyRecords, calendar: Calendar = .current) -> [WeeklyReflectionLine] {
        [
            finished(week.finished, calendar),
            habits(week.habits),
            focus(week.focus, calendar),
            mood(week.moods, calendar)
        ].filter { $0.records.isEmpty == false }
    }

    /// "14 tasks done · 5 habits", for the door.
    static func summary(for week: WeeklyRecords) -> String? {
        var facts: [String] = []
        if week.finished.isEmpty == false {
            facts.append(week.finished.count == 1
                ? String(localized: "1 task done")
                : String(localized: "\(week.finished.count) tasks done"))
        }
        if week.habits.isEmpty == false {
            facts.append(week.habits.count == 1
                ? String(localized: "1 habit")
                : String(localized: "\(week.habits.count) habits"))
        }
        return facts.isEmpty ? nil : facts.joined(separator: " · ")
    }

    private static func finished(_ tasks: [WeeklyRecords.Finished], _ calendar: Calendar) -> WeeklyReflectionLine {
        let records = tasks.sorted { $0.at < $1.at }.map {
            WeeklyReflectionLine.Record(id: $0.taskID, title: $0.title, detail: day($0.at, calendar), taskID: $0.taskID)
        }
        return WeeklyReflectionLine(kind: .finished, fact: "\(records.count)", records: records)
    }

    private static func habits(_ habits: [WeeklyRecords.Habit]) -> WeeklyReflectionLine {
        let records = habits
            .filter { $0.daysDone > 0 }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map { WeeklyReflectionLine.Record(id: $0.id, title: $0.title, detail: days($0.daysDone)) }
        return WeeklyReflectionLine(kind: .habits, fact: "\(records.count)", records: records)
    }

    private static func focus(_ sessions: [WeeklyRecords.Focus], _ calendar: Calendar) -> WeeklyReflectionLine {
        let kept = sessions.filter { $0.duration >= 60 }.sorted { $0.at < $1.at }
        return WeeklyReflectionLine(
            kind: .focus,
            fact: LifeBoardDuration.text(seconds: kept.reduce(0) { $0 + $1.duration }),
            records: kept.map {
                WeeklyReflectionLine.Record(
                    id: $0.id, title: day($0.at, calendar), detail: LifeBoardDuration.text(seconds: $0.duration)
                )
            }
        )
    }

    /// One row per day, holding the last mood recorded on it.
    private static func mood(_ moods: [WeeklyRecords.Mood], _ calendar: Calendar) -> WeeklyReflectionLine {
        let byDay = Dictionary(grouping: moods) { calendar.startOfDay(for: $0.day) }
        let records = byDay.keys.sorted().compactMap { key -> WeeklyReflectionLine.Record? in
            guard let last = byDay[key]?.max(by: { $0.day < $1.day }) else { return nil }
            return WeeklyReflectionLine.Record(id: last.id, title: day(key, calendar), detail: last.mood.displayName)
        }
        return WeeklyReflectionLine(kind: .mood, fact: days(records.count), records: records)
    }

    private static func days(_ count: Int) -> String {
        count == 1 ? String(localized: "1 day") : String(localized: "\(count) days")
    }

    /// "Tue, Dec 29".
    private static func day(_ date: Date, _ calendar: Calendar) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}
