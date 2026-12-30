import Foundation
import LifeBoardDomain

enum BriefingKind: String, CaseIterable, Codable, Hashable, Sendable {
    case morning
    case night
    case now
    case week
    case catchUp

    var title: String {
        switch self {
        case .morning: String(localized: "Morning")
        case .night: String(localized: "Night")
        case .now: String(localized: "Now")
        case .week: String(localized: "Week")
        case .catchUp: String(localized: "Catch-up")
        }
    }
}

/// A title the person wrote, and what it names. The kind stands in for the
/// title when names are kept quiet.
///
/// There is no kind for a journal entry, a note, a medicine or a tracker, so
/// none of them can be put in a briefing.
struct BriefingName: Equatable, Sendable {
    enum Kind: CaseIterable, Sendable {
        case task
        case event
        case routine
        case session
        case habit
    }

    let kind: Kind
    let title: String

    /// "1 task": what a card says when names are off.
    var quiet: String {
        switch kind {
        case .task: String(localized: "1 task")
        case .event: String(localized: "1 event")
        case .routine: String(localized: "1 routine")
        case .session: String(localized: "1 session")
        case .habit: String(localized: "1 habit")
        }
    }
}

struct BriefingItem: Equatable, Sendable {
    let name: BriefingName
    /// `nil` when it has a day but no time.
    var startAt: Date?
    let opens: ResolvedRecordRoute
}

/// What one line says, before it is worded. The card and the voice both start
/// here, so they cannot say different things.
///
/// The strings in it are app-made facts ("5h 20m"); a title only ever arrives
/// as a `BriefingName`.
enum BriefingContent: Equatable, Sendable {
    struct Streak: Equatable, Sendable {
        let name: BriefingName
        let days: Int
    }

    struct HabitWeek: Equatable, Sendable {
        let name: BriefingName
        let daysDone: Int
        /// The days the week asks for; `nil` when it asks for no fixed number.
        let goal: Int?
    }

    enum NowFact: Equatable, Sendable {
        case minutes(Int)
        case minutesLeft(Int)
        case paused
        case until(Date)
    }

    enum MoveTarget: Equatable, Sendable {
        case tomorrow
        case nextWeek
        /// Not all to the same day.
        case several
    }

    case nothingPlanned
    /// The day and its size: "4 planned", "5h 20m".
    case day(Date, facts: [String])
    case first(BriefingItem)
    case then(BriefingItem)
    case habitsToday(Int, best: Streak?)
    case fromEarlier(Int)
    /// Counts side by side: "5 done", "2 left".
    case tally([String])
    case focus(String)
    case habitsKept(DayHabitTally)
    case moved(Int, to: MoveTarget)
    case tomorrow(firstAt: Date)
    case now(BriefingName, NowFact?)
    case next(BriefingItem, minutesAway: Int?)
    /// A count and a time. A dose has no name anywhere in a briefing.
    case doses(Int, at: Date)
    case freeUntil(Date)
    case allDone(Int)
    case focusDone(String)
    case habitWeek([HabitWeek])
    case away(days: Int)
    case waiting(Int, oldestDays: Int?)
    case reconnect(BriefingName, HabitReconnectOffer)
    case today([String])
}

/// A label, its facts, and where a tap on it goes.
struct BriefingLine: Equatable, Sendable {
    let content: BriefingContent
    let label: String
    let facts: [String]
    /// The record, or the screen that shows what the line counts:
    /// `router.openLeaf(opens.route, in: opens.destination)`.
    let opens: ResolvedRecordRoute?

    init(_ content: BriefingContent, opens: ResolvedRecordRoute?, calendar: Calendar) {
        let words = content.cardWords(calendar: calendar)
        self.content = content
        label = words.first ?? ""
        facts = Array(words.dropFirst())
        self.opens = opens
    }

    /// "First · Write proposal · 9:00 AM".
    var text: String { ([label] + facts).joined(separator: RowFact.separator) }
}

struct Briefing: Equatable, Sendable {
    static let mostLines = 6

    let kind: BriefingKind
    /// The day it is about; for Now, the moment.
    let date: Date
    /// One to six.
    let lines: [BriefingLine]

    init(kind: BriefingKind, date: Date, lines: [BriefingLine], calendar: Calendar) {
        self.kind = kind
        self.date = date
        self.lines = lines.isEmpty
            ? [BriefingLine(.nothingPlanned, opens: nil, calendar: calendar)]
            : Array(lines.prefix(Self.mostLines))
    }

    /// False when there is nothing to say, and so no play button.
    var isSpeakable: Bool { lines.contains { $0.content != .nothingPlanned } }
}
