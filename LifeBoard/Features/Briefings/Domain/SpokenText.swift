import Foundation
import LifeBoardDomain

struct SpokenSentence: Equatable, Sendable {
    let text: String
    /// The line it reads, for the highlight and "hear from here".
    let lineIndex: Int
    /// The bundled voice speaks English in Latin letters; anything else goes to
    /// the system's.
    let needsSystemVoice: Bool
}

/// Turns a briefing into the sentences a voice reads, one or two a line.
struct SpokenText: Sendable {
    let calendar: Calendar
    /// The language the app is shown in.
    let language: String
    let uses24HourClock: Bool
    /// Off: "First task at nine", for reading aloud among other people.
    var saysNames: Bool
    /// The day it is read on; by default the day the briefing is about.
    var today: Date?

    init(
        calendar base: Calendar = .current,
        locale: Locale = .current,
        timeZone: TimeZone = .current,
        language: String = Bundle.main.preferredLocalizations.first ?? "en",
        uses24HourClock: Bool? = nil,
        saysNames: Bool = true,
        today: Date? = nil
    ) {
        var calendar = base
        calendar.locale = locale
        calendar.timeZone = timeZone
        self.calendar = calendar
        self.language = language
        self.uses24HourClock = uses24HourClock
            ?? (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("a") == false)
        self.saysNames = saysNames
        self.today = today
    }

    private var isEnglish: Bool { language.lowercased().prefix { $0.isLetter } == "en" }

    /// Empty when the briefing has nothing to say.
    func sentences(for briefing: Briefing) -> [SpokenSentence] {
        guard briefing.isSpeakable else { return [] }
        let clock = SpokenClock(
            uses24Hour: uses24HourClock, calendar: calendar, times: briefing.lines.compactMap(\.content.spokenTime)
        )
        let today = today ?? briefing.date
        return briefing.lines.enumerated().flatMap { index, line in
            let isUnsayable = saysNames && line.content.names.contains { SpokenTitle.text($0.title).isEmpty }
            let texts = isEnglish ? english(line.content, clock: clock, today: today) : asWritten(line.content)
            return texts.map { text in
                SpokenSentence(
                    text: Self.closed(text), lineIndex: index,
                    needsSystemVoice: isEnglish == false || isUnsayable || SpokenTitle.hasOtherScript(text)
                )
            }
        }
    }

    /// The card's own translated words. The system voice reads digits and
    /// times in its language by itself.
    private func asWritten(_ content: BriefingContent) -> [String] {
        let words = content.cardWords(calendar: calendar) { name in
            saysNames ? Self.sayable(SpokenTitle.text(name.title)) ?? name.quiet : name.quiet
        }
        return [words.joined(separator: ", ")]
    }

    // MARK: English

    private func english(_ content: BriefingContent, clock: SpokenClock, today: Date) -> [String] {
        func say(_ fact: String) -> String { SpokenWords.text(fact, clock: clock) }
        /// A fact inside a sentence keeps its small letter.
        func inner(_ fact: String) -> String {
            let words = say(fact)
            return words.prefix(1).lowercased() + words.dropFirst()
        }
        switch content {
        case .nothingPlanned:
            return []
        case .day(let date, let facts):
            return [SpokenWords.day(date, today: today, calendar: calendar)]
                + (facts.isEmpty ? [] : [say(facts.joined(separator: ", "))])
        case .first(let item):
            guard let name = title(item.name, clock) else {
                guard let start = item.startAt else { return ["First, one \(noun(item.name))"] }
                return ["First \(noun(item.name)) at \(clock.words(start))"]
            }
            return ["First, \(name)\(at(item.startAt, clock))"]
        case .then(let item):
            guard let name = title(item.name, clock) else { return ["One \(noun(item.name))\(at(item.startAt, clock))"] }
            return ["Then \(name)\(at(item.startAt, clock))"]
        case .now(let name, let fact):
            let detail = fact.map { ", \(nowFact($0, clock: clock))" } ?? ""
            return ["Now, \(title(name, clock) ?? "one \(noun(name))")\(detail)"]
        case .next(let item, let minutesAway):
            let away = minutesAway.map { ", in \(SpokenWords.count($0, "minute", "minutes"))" } ?? ""
            return ["Next, \(title(item.name, clock) ?? "one \(noun(item.name))")\(at(item.startAt, clock))\(away)"]
        case .fromEarlier(let count):
            return [say("\(count) from earlier")]
        case .tally(let counts):
            return [say(counts.joined(separator: ", "))]
        case .focus(let duration):
            return ["\(say(duration)) of focus"]
        case .focusDone(let duration):
            return ["Focus done, \(inner(duration))"]
        case .moved(let count, let target):
            let place = switch target {
            case .tomorrow: " to tomorrow"
            case .nextWeek: " to next week"
            case .several: ""
            }
            return [say("\(count) moved") + place]
        case .tomorrow(let start):
            return ["Tomorrow starts at \(clock.words(start))"]
        case .doses(let count, let date):
            return [SpokenWords.capitalised("\(SpokenWords.count(count, "dose", "doses")) at \(clock.words(date))")]
        case .freeUntil(let date):
            return ["Free until \(clock.words(date))"]
        case .allDone(let count):
            return ["All done", say("\(count) of \(count) today")]
        case .away(let days):
            return ["Away \(SpokenWords.count(days, "day", "days"))"]
        case .waiting(let count, let oldestDays):
            let oldest = oldestDays.map { ", the oldest \(SpokenWords.count($0, "day", "days"))" } ?? ""
            return [say("\(count) from earlier") + oldest]
        case .today(let facts):
            return ["Today, \(inner(facts.joined(separator: ", ")))"]
        case .habitsToday, .habitsKept, .habitWeek, .reconnect:
            return habits(content, clock: clock, inner: inner)
        }
    }

    private func habits(_ content: BriefingContent, clock: SpokenClock, inner: (String) -> String) -> [String] {
        switch content {
        case .habitsToday(let count, let best):
            let today = SpokenWords.capitalised(SpokenWords.count(count, "habit", "habits")) + " today"
            guard let best else { return [today] }
            return [today, "\(title(best.name, clock) ?? "One habit") is on \(SpokenWords.count(best.days, "day", "days"))"]
        case .habitsKept(let tally):
            let kept = SpokenWords.capitalised(SpokenWords.number(tally.kept))
            return ["\(kept) of \(SpokenWords.count(tally.due, "habit", "habits"))"]
        case .habitWeek(let habits):
            let facts = habits.map { habit in
                let days = habit.goal.map { "\(SpokenWords.number(habit.daysDone)) of \(SpokenWords.number($0))" }
                    ?? SpokenWords.count(habit.daysDone, "day", "days")
                return title(habit.name, clock).map { "\($0) \(days)" } ?? days
            }
            return [(saysNames ? "" : "Habits, ") + facts.joined(separator: ", ")]
        case .reconnect(let name, let offer):
            return ["\(title(name, clock) ?? "One habit"), \(inner(HabitStreakLines.reconnect(offer)))"]
        default:
            return []
        }
    }

    private func nowFact(_ fact: BriefingContent.NowFact, clock: SpokenClock) -> String {
        switch fact {
        case .minutes(let minutes): Self.duration(minutes)
        case .minutesLeft(let minutes): "\(Self.duration(minutes)) left"
        case .paused: "paused"
        case .until(let date): "until \(clock.words(date))"
        }
    }

    private static func duration(_ minutes: Int) -> String {
        guard minutes >= 60 else { return SpokenWords.count(minutes, "minute", "minutes") }
        let rest = minutes % 60
        return SpokenWords.count(minutes / 60, "hour", "hours") + (rest == 0 ? "" : " \(SpokenWords.number(rest))")
    }

    private func at(_ date: Date?, _ clock: SpokenClock) -> String {
        date.map { " at \(clock.words($0))" } ?? ""
    }

    /// `nil` when names are off, or when nothing in the title can be said.
    private func title(_ name: BriefingName, _ clock: SpokenClock) -> String? {
        guard saysNames else { return nil }
        return Self.sayable(SpokenWords.plain(SpokenTitle.text(name.title), clock: clock))
    }

    private static func sayable(_ text: String) -> String? { text.isEmpty ? nil : text }

    private func noun(_ name: BriefingName) -> String {
        switch name.kind {
        case .task: "task"
        case .event: "event"
        case .routine: "routine"
        case .session: "session"
        case .habit: "habit"
        }
    }

    private static func closed(_ text: String) -> String {
        text.last.map { ".?!…".contains($0) } == true ? text : text + "."
    }
}

private extension BriefingContent {
    var names: [BriefingName] {
        switch self {
        case .first(let item), .then(let item), .next(let item, _): [item.name]
        case .now(let name, _), .reconnect(let name, _): [name]
        case .habitsToday(_, let best): best.map { [$0.name] } ?? []
        case .habitWeek(let habits): habits.map(\.name)
        default: []
        }
    }

    /// The clock time a line says, to find two that would sound the same.
    var spokenTime: Date? {
        switch self {
        case .first(let item), .then(let item), .next(let item, _): item.startAt
        case .tomorrow(let date), .doses(_, let date), .freeUntil(let date), .now(_, .until(let date)?): date
        default: nil
        }
    }
}
