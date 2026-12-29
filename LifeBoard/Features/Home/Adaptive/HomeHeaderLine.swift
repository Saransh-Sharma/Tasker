import Observation
import SwiftUI
import LifeBoardDomain

/// The line under Home's greeting: "Tue, Dec 29 · 6 tasks · 3h 10m".
struct HomeHeaderLine: Equatable {
    var date: String
    var taskCount = 0
    var planned: TimeInterval = 0
    /// Set only when the work left runs past the time left. The header never
    /// shows it; `HomeOverrunRow` does.
    var finish: Date?
    var now = Date()
    var calendar = Calendar.current

    init(
        date: String, taskCount: Int = 0, planned: TimeInterval = 0,
        finish: Date? = nil, now: Date = Date(), calendar: Calendar = .current
    ) {
        self.date = date
        self.taskCount = taskCount
        self.planned = planned
        self.finish = finish
        self.now = now
        self.calendar = calendar
    }

    init(date: String, facts: HomeDayFacts?, now: Date, calendar: Calendar = .current) {
        // Yesterday's numbers never sit beside today's date.
        guard let facts, calendar.isDate(facts.day, inSameDayAs: now) else {
            self.init(date: date, now: now, calendar: calendar)
            return
        }
        self.init(
            date: date, taskCount: facts.openTaskCount, planned: facts.plannedDuration,
            finish: facts.workingIntervals.flatMap {
                HomeDaySize.finish(work: facts.plannedDuration, workingIntervals: $0, busy: facts.busy, now: now, calendar: calendar)
            },
            now: now, calendar: calendar
        )
    }

    /// What fits beside the header's buttons on a 393 pt phone, in characters
    /// of the date line's font.
    static let characterLimit = 33

    /// One line. The time goes first when room is short, then the count.
    var text: String { text(limit: Self.characterLimit) }

    func text(limit: Int) -> String {
        let candidates = [[date, tasksText, Self.compact(planned)], [date, tasksText]]
            .map { $0.compactMap { $0 }.joined(separator: RowFact.separator) }
        return candidates.first { $0.count <= limit } ?? date
    }

    /// Everything after the date, longest first, for the row it gets to itself
    /// at accessibility sizes.
    var facts: [String] {
        guard let tasksText else { return [Self.compact(planned)].compactMap { $0 } }
        guard let time = Self.compact(planned) else { return [tasksText] }
        return [tasksText + RowFact.separator + time, tasksText]
    }

    var spokenFacts: String {
        [tasksText, planned >= 60 ? LifeBoardDuration.text(seconds: planned) : nil]
            .compactMap { $0 }.joined(separator: RowFact.separator)
    }

    /// "Done by 9:40 PM", or "3h over" for the part that cannot be done today.
    var overrunText: String? {
        overrun { Self.compact($0) }
    }

    var spokenOverrun: String? {
        overrun { LifeBoardDuration.text(seconds: $0) }
    }

    private func overrun(_ duration: (TimeInterval) -> String?) -> String? {
        guard let finish else { return nil }
        if let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)), finish > midnight {
            return duration(finish.timeIntervalSince(midnight)).map { String(localized: "\($0) over") }
        }
        let time = finish.formatted(Date.FormatStyle(
            date: .omitted, time: .shortened,
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ))
        return String(localized: "Done by \(time)")
    }

    private var tasksText: String? {
        guard taskCount > 0 else { return nil }
        return taskCount == 1 ? String(localized: "1 task") : String(localized: "\(taskCount) tasks")
    }

    /// "3h 10m", "3h", "45m": short enough to share a line with the date.
    private static func compact(_ seconds: TimeInterval) -> String? {
        let minutes = Int((seconds / 60).rounded())
        guard minutes > 0 else { return nil }
        if minutes < 60 { return String(localized: "\(minutes)m") }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? String(localized: "\(hours)h") : String(localized: "\(hours)h \(rest)m")
    }
}

/// Carries today's facts from Home to the header, which the shell draws beside
/// Home and which cannot reach Home's own store. Holds counts and times only.
@MainActor
@Observable
final class HomeHeaderFeed {
    static let shared = HomeHeaderFeed()
    private(set) var facts: HomeDayFacts?

    func publish(_ next: HomeDayFacts?) {
        guard let next, next != facts else { return }
        facts = next
    }

    func line(date: String, now: Date) -> HomeHeaderLine {
        HomeHeaderLine(date: date, facts: facts, now: now)
    }
}

/// Keeps `HomeHeaderFeed` current without Home's own body reading the facts.
struct HomeHeaderFactsPublisher: ViewModifier {
    let lifeOSStore: HomeLifeOSProjectionStore

    func body(content: Content) -> some View {
        content.onChange(of: lifeOSStore.dayFacts, initial: true) { _, facts in
            HomeHeaderFeed.shared.publish(facts)
        }
    }
}

/// The facts on the controls' row at accessibility sizes, where the date keeps
/// a line of its own. One line: the time goes when it does not fit.
struct HomeHeaderFactsView: View {
    let line: HomeHeaderLine

    var body: some View {
        if let whole = line.facts.first, let short = line.facts.last {
            ViewThatFits(in: .horizontal) {
                Text(whole)
                Text(short)
            }
            .lifeboardFont(.support)
            .monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(line.spokenFacts)
        }
    }
}
