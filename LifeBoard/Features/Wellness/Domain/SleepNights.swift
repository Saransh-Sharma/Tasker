import Foundation

/// One night's sleep, from Apple Health where it has one, else logged by hand.
public struct SleepNight: Equatable, Sendable {
    public let startedAt: Date
    public let endedAt: Date
    /// Time asleep. Never time awake, and never a score.
    public let asleep: TimeInterval
    /// The records behind it, oldest first.
    public let notes: [SleepNote]

    public var isImported: Bool {
        notes.contains { $0.source.permitsManualCorrection == false }
    }

    /// "How rested?", 1 to 5, kept on one of the night's own records.
    public var rating: Int? { ratedNote?.quality }

    /// The record that holds the rating: the one already rated, else the longest.
    public var ratedNote: SleepNote? {
        notes.first { $0.quality != nil } ?? notes.max { $0.duration < $1.duration }
    }
}

public enum SleepNights {
    /// `HKCategoryValueSleepAnalysis` as the importer stores it.
    private enum Stage {
        static let inBed = 0
        static let awake = 2
    }

    /// Two records closer than this are one night; an afternoon nap is not
    /// part of the night before it.
    private static let longestWaking: TimeInterval = 2 * 3_600

    /// The night that ended today, or nil. An older night is never "last night".
    public static func lastNight(
        in notes: [SleepNote],
        now: Date = Date(),
        calendar: Calendar = .autoupdatingCurrent
    ) -> SleepNight? {
        let imported = notes.filter { $0.source.permitsManualCorrection == false }
        let manual = notes.filter { $0.source.permitsManualCorrection }
        return night(in: imported, now: now, calendar: calendar)
            ?? night(in: manual, now: now, calendar: calendar)
    }

    /// The longest sleep that ended today and began before noon, so a nap after
    /// lunch does not stand in for a night nobody recorded.
    private static func night(in notes: [SleepNote], now: Date, calendar: Calendar) -> SleepNight? {
        let today = calendar.startOfDay(for: now)
        guard let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: today) else { return nil }
        return stretches(notes)
            .filter { $0.endedAt >= today && $0.endedAt <= now && $0.startedAt < noon && $0.asleep > 0 }
            .max { $0.asleep < $1.asleep }
    }

    private static func stretches(_ notes: [SleepNote]) -> [SleepNight] {
        var groups: [[SleepNote]] = []
        var end = Date.distantPast
        for note in notes.sorted(by: { $0.startedAt < $1.startedAt }) {
            if groups.isEmpty || note.startedAt.timeIntervalSince(end) > longestWaking {
                groups.append([note])
                end = note.endedAt
            } else {
                groups[groups.count - 1].append(note)
                end = max(end, note.endedAt)
            }
        }
        return groups.compactMap { group in
            guard let start = group.map(\.startedAt).min(), let end = group.map(\.endedAt).max() else { return nil }
            return SleepNight(startedAt: start, endedAt: end, asleep: asleep(group), notes: group)
        }
    }

    /// Overlapping records from two devices count once. Time in bed is used
    /// only when nothing recorded sleep itself.
    private static func asleep(_ notes: [SleepNote]) -> TimeInterval {
        let sleeping = notes.filter { $0.healthStageValue != Stage.inBed && $0.healthStageValue != Stage.awake }
        let counted = sleeping.isEmpty ? notes.filter { $0.healthStageValue != Stage.awake } : sleeping
        var total: TimeInterval = 0
        var covered = Date.distantPast
        for note in counted.sorted(by: { $0.startedAt < $1.startedAt }) {
            let start = max(covered, note.startedAt)
            guard note.endedAt > start else { continue }
            total += note.endedAt.timeIntervalSince(start)
            covered = note.endedAt
        }
        return total
    }
}
