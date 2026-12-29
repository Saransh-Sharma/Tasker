import Foundation

struct EvaAppliedRunHistoryEntry: Codable, Equatable, Identifiable {
    var id: UUID { runID }
    let runID: UUID
    let threadID: String
    let prompt: String
    let summary: String
    let appliedCards: [EvaProposalCard]
    let discardedCardCount: Int
    let contextReceipt: EvaContextReceipt
    let appliedAt: Date
    let undoExpiresAt: Date
    let status: String
    let undoStatus: String
    /// When the change was taken back. Optional so entries stored before this
    /// still decode.
    var undoneAt: Date? = nil
}

final class EvaAppliedRunHistoryStore: @unchecked Sendable {
    static let shared = EvaAppliedRunHistoryStore()

    private let defaults: UserDefaults
    private let key = "feature.eva.applied_run_history.entries"
    private let maxEntries = 50

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func record(_ entry: EvaAppliedRunHistoryEntry) {
        var current = entries()
        current.removeAll { $0.runID == entry.runID }
        current.insert(entry, at: 0)
        if current.count > maxEntries {
            current = Array(current.prefix(maxEntries))
        }
        save(current)
    }

    /// Marks a run as undone. It keeps its place in the list.
    func markUndone(runID: UUID, at date: Date = Date()) {
        var current = entries()
        guard let index = current.firstIndex(where: { $0.runID == runID }) else { return }
        current[index].undoneAt = date
        save(current)
    }

    func entries() -> [EvaAppliedRunHistoryEntry] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([EvaAppliedRunHistoryEntry].self, from: data)) ?? []
    }

    private func save(_ entries: [EvaAppliedRunHistoryEntry]) {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: key)
        }
    }

    func clear() {
        defaults.removeObject(forKey: key)
    }
}

/// One day of the applied-changes list.
struct EvaAppliedRunHistoryDay: Identifiable, Equatable {
    /// Midnight, in the person's calendar.
    let id: Date
    let title: String
    let entries: [EvaAppliedRunHistoryEntry]

    /// Newest day first, newest change first within it.
    static func grouping(
        _ entries: [EvaAppliedRunHistoryEntry],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [EvaAppliedRunHistoryDay] {
        Dictionary(grouping: entries) { calendar.startOfDay(for: $0.appliedAt) }
            .sorted { $0.key > $1.key }
            .map { day, entries in
                EvaAppliedRunHistoryDay(
                    id: day,
                    title: title(for: day, now: now, calendar: calendar),
                    entries: entries.sorted { $0.appliedAt > $1.appliedAt }
                )
            }
    }

    private static func title(for day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return String(localized: "Today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(day, inSameDayAs: yesterday) {
            return String(localized: "Yesterday")
        }
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return day.formatted(style)
    }
}

extension EvaAppliedRunHistoryEntry {
    /// The line under a change: its time and count, or when it was undone.
    func statusLine(now: Date = Date()) -> String {
        if let undoneAt {
            return String(localized: "Undone · \(Self.clock(undoneAt))")
        }
        let time = Self.clock(appliedAt)
        if status == "dismissed" { return String(localized: "\(time) · Not applied") }
        let count = appliedCards.count
        let applied = discardedCardCount > 0
            ? String(localized: "\(count) applied, \(discardedCardCount) skipped")
            : String(localized: "\(count) applied")
        if undoStatus == AssistantCardStatus.undoAvailable.rawValue, undoExpiresAt > now {
            let until = Self.clock(undoExpiresAt)
            return String(localized: "\(time) · \(applied) · Undo until \(until)")
        }
        return String(localized: "\(time) · \(applied) · Undo expired")
    }

    private static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
