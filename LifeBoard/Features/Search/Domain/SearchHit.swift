import Foundation

/// The kinds of record search opens, in the order ties are shown.
enum SearchKind: Int, CaseIterable, Sendable {
    case task, habit, note, project, moment, journal, setting

    var label: String {
        switch self {
        case .task: String(localized: "task")
        case .habit: String(localized: "habit")
        case .note: String(localized: "note")
        case .project: String(localized: "project")
        case .moment: String(localized: "life moment")
        case .journal: String(localized: "journal")
        case .setting: String(localized: "setting")
        }
    }
}

enum SearchScope: String, CaseIterable, Identifiable, Sendable {
    case all, tasks, habits, notes, more

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .tasks: String(localized: "Tasks")
        case .habits: String(localized: "Habits")
        case .notes: String(localized: "Notes")
        case .more: String(localized: "More")
        }
    }

    func includes(_ kind: SearchKind) -> Bool {
        switch self {
        case .all: true
        case .tasks: kind == .task
        case .habits: kind == .habit
        case .notes: kind == .note
        case .more: [.project, .moment, .journal, .setting].contains(kind)
        }
    }

    var emptyTitle: String {
        switch self {
        case .all: String(localized: "No results")
        case .tasks: String(localized: "No results in Tasks")
        case .habits: String(localized: "No results in Habits")
        case .notes: String(localized: "No results in Notes")
        case .more: String(localized: "No results in More")
        }
    }
}

/// One row: "Call bank" over "task · Tomorrow 3:00 PM".
struct SearchHit: Identifiable, Equatable, Sendable {
    let id: String
    let kind: SearchKind
    let title: String
    let fact: String?
    let rank: SearchRank
    let route: AppRoute

    init(kind: SearchKind, recordID: String, title: String, fact: String?, rank: SearchRank, route: AppRoute) {
        id = Self.id(kind: kind, recordID: recordID)
        self.kind = kind
        self.title = title
        self.fact = fact
        self.rank = rank
        self.route = route
    }

    static func id(kind: SearchKind, recordID: String) -> String { "\(kind).\(recordID)" }

    var detail: String {
        [kind.label, fact].compactMap { $0 }.joined(separator: " · ")
    }
}

struct SearchResults: Equatable, Sendable {
    var hits: [SearchHit] = []
    /// Shown whatever was typed: a row only on a match would reveal the match.
    var showsLockedJournal = false
    /// A source couldn’t be read, so the list may be short.
    var isIncomplete = false

    var hasJournal: Bool { hits.contains { $0.kind == .journal } }

    mutating func removeJournal() {
        hits.removeAll { $0.kind == .journal }
    }
}
