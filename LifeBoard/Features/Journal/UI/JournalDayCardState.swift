import Foundation
import LifeBoardDomain
import LifeBoardUI

enum JournalDayFactKind: String, CaseIterable, Sendable {
    case tasks, habits, focus
}

/// One fact on the day's page: what the chip says, and the plain sentence it
/// becomes when the person takes it.
struct JournalDayFact: Identifiable, Equatable {
    let kind: JournalDayFactKind
    let symbol: String
    let count: String
    let sentence: String
    var id: JournalDayFactKind { kind }
}

extension JournalDayFacts {
    var items: [JournalDayFact] {
        lines.compactMap { line -> JournalDayFact? in
            switch line.symbol {
            case "checkmark.circle":
                JournalDayFact(
                    kind: .tasks, symbol: "checkmark",
                    count: tasksDone.count == 1 ? String(localized: "1 task") : String(localized: "\(tasksDone.count) tasks"),
                    sentence: line.text + "."
                )
            case "repeat":
                JournalDayFact(
                    kind: .habits, symbol: line.symbol,
                    count: habitsDone.count == 1 ? String(localized: "1 habit") : String(localized: "\(habitsDone.count) habits"),
                    sentence: line.text + "."
                )
            case "timer":
                JournalDayFact(
                    kind: .focus, symbol: "clock",
                    count: LifeBoardDuration.text(minutes: focusMinutes),
                    sentence: line.text + "."
                )
            default:
                nil
            }
        }
    }
}

/// What today's card shows, worked out from the day, its facts and the words
/// being written. No view and no storage, so each rule can be tested.
struct JournalDayCardState: Equatable {
    enum FactsDisplay: Equatable {
        case hidden
        case open([JournalDayFact])
        /// After Close the day: "4 tasks · 3 habits · 50 min".
        case folded(String)
    }

    let facts: JournalDayFacts
    let blocks: [JournalBlockValue]
    /// From the day's close itself, which may leave no journal entry.
    let isClosed: Bool
    private(set) var text: String
    private(set) var usedFacts: Set<JournalDayFactKind>

    init(
        facts: JournalDayFacts,
        blocks: [JournalBlockValue],
        isClosed: Bool = false,
        text: String = "",
        usedFacts: Set<JournalDayFactKind> = []
    ) {
        self.facts = facts
        self.blocks = blocks
        self.isClosed = isClosed
        self.text = text
        // A page with no words holds no facts, whatever was added earlier.
        let isBlank = Self.isBlank(text) && blocks.contains { $0.kind == .text } == false
        self.usedFacts = isBlank ? [] : usedFacts
    }

    /// A mood alone leaves the page unwritten, so the prompt stays.
    var hasEntry: Bool { blocks.contains { $0.kind != .mood } }

    var canSave: Bool { Self.isBlank(text) == false }

    var factsDisplay: FactsDisplay {
        let items = facts.items
        if items.isEmpty { return .hidden }
        return isClosed ? .folded(items.map(\.count).joined(separator: " · ")) : .open(items)
    }

    var latestMoodBlock: JournalBlockValue? { blocks.last { $0.mood != nil } }

    /// The date line already names the latest mood, so its row shows only when
    /// it says more: an energy level or a reason. Editing shows every row.
    func rows(isEditing: Bool) -> [JournalBlockValue] {
        guard isEditing == false, let latest = latestMoodBlock,
              latest.energy == nil, latest.text?.isEmpty != false else { return blocks }
        return blocks.filter { $0.id != latest.id }
    }

    /// Puts the fact on its own line at the end of the page, once.
    mutating func add(_ fact: JournalDayFact) -> Bool {
        guard isClosed == false, usedFacts.insert(fact.kind).inserted else { return false }
        let page = Self.isBlank(text) ? "" : text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        text = page + fact.sentence + " "
        return true
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Which facts today's page already took, so a relaunch still shows the trace.
/// Holds the kind and the date, never the words.
struct JournalUsedFacts {
    private static let key = "lifeboard.journal.usedFacts.v1"
    var defaults: UserDefaults = .standard

    func load(day: Date = Date(), calendar: Calendar = .current) -> Set<JournalDayFactKind> {
        let stored = defaults.dictionary(forKey: Self.key) as? [String: [String]]
        return Set((stored?[Self.stamp(day, calendar)] ?? []).compactMap(JournalDayFactKind.init(rawValue:)))
    }

    func save(_ facts: Set<JournalDayFactKind>, day: Date = Date(), calendar: Calendar = .current) {
        defaults.set([Self.stamp(day, calendar): facts.map(\.rawValue)], forKey: Self.key)
    }

    private static func stamp(_ day: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}
