import Observation
import SwiftUI
import LifeBoardDomain

/// The line under Home's greeting: "Tue, Dec 29 · 6 tasks · 3h 10m".
struct HomeHeaderLine: Equatable {
    var date: String
    var taskCount = 0
    var planned: TimeInterval = 0
    /// Set only when the work left runs past the time left.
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

    var text: String { [date, facts].compactMap { $0 }.joined(separator: RowFact.separator) }

    /// Everything after the date, or `nil` when there is nothing to add.
    var facts: String? { joined(planned: Self.compact(planned)) }

    var spokenFacts: String? { joined(planned: planned >= 60 ? LifeBoardDuration.text(seconds: planned) : nil) }

    private func joined(planned: String?) -> String? {
        let parts = [tasksText, planned, finishText].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: RowFact.separator)
    }

    private var tasksText: String? {
        guard taskCount > 0 else { return nil }
        return taskCount == 1 ? String(localized: "1 task") : String(localized: "\(taskCount) tasks")
    }

    private var finishText: String? {
        guard let finish else { return nil }
        guard calendar.isDate(finish, inSameDayAs: now) else { return String(localized: "done after midnight") }
        let time = finish.formatted(Date.FormatStyle(
            date: .omitted, time: .shortened,
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ))
        return String(localized: "done by \(time)")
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

/// The facts beside the date. A day that runs over opens the day in Plan.
struct HomeHeaderFactsView: View {
    let line: HomeHeaderLine
    let router: AppRouter
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let facts = line.facts {
            if line.finish == nil {
                text(facts)
            } else {
                Button {
                    Haptic.pick.play()
                    router.navigate(.planDay, in: .plan)
                } label: {
                    HStack(spacing: 4) {
                        text(facts)
                        Image(systemName: "chevron.right")
                            .lifeboardFont(.caption2)
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(line.spokenFacts ?? facts)
                .accessibilityHint("Opens today in Plan")
                .accessibilityIdentifier("home.header.daySize")
            }
        }
    }

    private func text(_ facts: String) -> some View {
        // Beside the date the separator joins them; on its own row it would dangle.
        Text(typeSize.isAccessibilitySize ? facts : "· \(facts)")
            .lifeboardFont(.support)
            .monospacedDigit()
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(line.spokenFacts ?? facts)
    }
}
