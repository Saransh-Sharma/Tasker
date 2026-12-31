import Foundation
import LifeBoardDomain

/// Everything the habit editor can change, for a new habit and a saved one.
public struct HabitEditorDraft: Equatable {
    public var title: String
    public var notes: String
    public var kind: AddHabitKind
    public var trackingMode: AddHabitTrackingMode
    public var cadence: HabitCadenceDraft
    public var targetConfig: HabitTargetConfig
    public var lifeAreaID: UUID?
    public var projectID: UUID?
    public var reminderWindowStart: String
    public var reminderWindowEnd: String
    public var iconSearchQuery: String
    public var selectedIconSymbolName: String?
    public var colorHex: String
    /// Planned days off for a habit not saved yet. A saved habit's live in its
    /// `HabitResiliencePolicy`, so reading a row leaves this empty.
    var daysOff: Set<PlanningDay> = []

    /// A new habit: every day, just done, no reminder.
    init() {
        title = ""
        notes = ""
        kind = .positive
        trackingMode = .dailyCheckIn
        cadence = .daily()
        targetConfig = HabitTargetConfig(target: .binary)
        reminderWindowStart = ""
        reminderWindowEnd = ""
        iconSearchQuery = ""
        colorHex = ""
    }

    public init(row: HabitLibraryRow) {
        title = row.title
        notes = row.notes ?? ""
        kind = row.kind == .positive ? .positive : .negative
        trackingMode = row.trackingMode == .dailyCheckIn ? .dailyCheckIn : .lapseOnly
        cadence = row.cadence
        targetConfig = row.targetConfig ?? HabitTargetConfig(
            notes: row.notes,
            target: row.kind == .negative ? .avoidance : .binary
        )
        lifeAreaID = row.lifeAreaID
        projectID = row.projectID
        reminderWindowStart = row.reminderWindowStart ?? ""
        reminderWindowEnd = row.reminderWindowEnd ?? ""
        iconSearchQuery = ""
        selectedIconSymbolName = row.icon?.symbolName
        colorHex = row.colorHex ?? ""
    }

    public var hasReminderWindow: Bool {
        reminderWindowStart.nilIfBlank != nil || reminderWindowEnd.nilIfBlank != nil
    }

    public var reminderWindowStartPickerDate: Date {
        get {
            HabitReminderWindowPickerCodec.date(fromHHmm: reminderWindowStart, fallbackMinutes: 9 * 60)
        }
        set {
            reminderWindowStart = HabitReminderWindowPickerCodec.hhmm(from: newValue)
            repairReminderWindowEndIfNeeded()
        }
    }

    public var reminderWindowEndPickerDate: Date {
        get {
            HabitReminderWindowPickerCodec.date(fromHHmm: reminderWindowEnd, fallbackMinutes: 17 * 60)
        }
        set {
            reminderWindowEnd = HabitReminderWindowPickerCodec.hhmm(from: newValue)
        }
    }

    public mutating func ensureReminderWindowDefaults() {
        if reminderWindowStart.nilIfBlank == nil {
            reminderWindowStart = "09:00"
        }
        if reminderWindowEnd.nilIfBlank == nil {
            reminderWindowEnd = "17:00"
        }
        repairReminderWindowEndIfNeeded()
    }

    public mutating func clearReminderWindow() {
        reminderWindowStart = ""
        reminderWindowEnd = ""
    }

    private mutating func repairReminderWindowEndIfNeeded() {
        reminderWindowEnd = HabitReminderWindowPickerCodec.repairedEnd(start: reminderWindowStart, end: reminderWindowEnd)
    }
}

func habitReminderWindowValidationError(start: String?, end: String?) -> String? {
    let normalizedStart = start?.normalizedHHmm
    let normalizedEnd = end?.normalizedHHmm
    if start != nil, normalizedStart == nil {
        return String(localized: "Choose a start time.")
    }
    if end != nil, normalizedEnd == nil {
        return String(localized: "Choose an end time.")
    }
    if let startMinutes = normalizedStart?.minutesSinceMidnight,
       let endMinutes = normalizedEnd?.minutesSinceMidnight,
       endMinutes <= startMinutes {
        return String(localized: "End time must be after start.")
    }
    return nil
}

enum HabitReminderWindowPickerCodec {
    static func date(fromHHmm value: String, fallbackMinutes: Int) -> Date {
        let minutes = value.nilIfBlank?.normalizedHHmm?.minutesSinceMidnight ?? fallbackMinutes
        let clampedMinutes = max(0, min(minutes, (23 * 60) + 59))
        let calendar = Calendar.current
        return calendar.date(
            bySettingHour: clampedMinutes / 60,
            minute: clampedMinutes % 60,
            second: 0,
            of: calendar.startOfDay(for: Date())
        ) ?? Date()
    }

    static func hhmm(from date: Date) -> String {
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        return String(format: "%02d:%02d", hour, minute)
    }

    /// `end`, or an hour after `start` when it is missing or not later.
    static func repairedEnd(start: String, end: String) -> String {
        guard let startMinutes = start.normalizedHHmm?.minutesSinceMidnight else { return end }
        if let endMinutes = end.normalizedHHmm?.minutesSinceMidnight, endMinutes > startMinutes { return end }
        return hhmm(minutesSinceMidnight: min(startMinutes + 60, (23 * 60) + 59))
    }

    static func hhmm(minutesSinceMidnight minutes: Int) -> String {
        let clampedMinutes = max(0, min(minutes, (23 * 60) + 59))
        return String(format: "%02d:%02d", clampedMinutes / 60, clampedMinutes % 60)
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var normalizedHHmm: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...23).contains(hour),
              (0...59).contains(minute) else {
            return nil
        }
        return String(format: "%02d:%02d", hour, minute)
    }

    var minutesSinceMidnight: Int? {
        guard let normalizedHHmm else { return nil }
        let parts = normalizedHHmm.split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]) else {
            return nil
        }
        return (hour * 60) + minute
    }
}
