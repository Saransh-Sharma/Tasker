import CryptoKit
import Foundation

/// Which doses should exist, and how one dose changes when it is logged.
/// Records only what the person scheduled; it never suggests a dose.
enum MedicationDoseSchedule {
    static let snoozeInterval: TimeInterval = 15 * 60

    /// The doses `schedule` calls for on `day` that `existing` does not hold.
    ///
    /// Nothing is due from before the medication was added or last edited, so
    /// a new 8:00 AM schedule saved at noon does not open with a missed dose.
    static func dueDoses(
        for schedule: MedicationScheduleValue,
        of medication: MedicationDefinitionValue,
        on day: Date,
        existing: [MedicationEventValue],
        calendar: Calendar = .current
    ) -> [MedicationEventValue] {
        guard let dose = scheduledDose(for: schedule, of: medication, on: day, calendar: calendar),
              dose.scheduledAt >= max(medication.createdAt, medication.updatedAt),
              existing.contains(where: { fills($0, dose, calendar: calendar) }) == false else { return [] }
        return [dose]
    }

    /// The first scheduled dose at or after `date`, within a week, that
    /// `existing` does not already hold.
    static func nextDose(
        for schedule: MedicationScheduleValue,
        of medication: MedicationDefinitionValue,
        after date: Date,
        existing: [MedicationEventValue] = [],
        calendar: Calendar = .current
    ) -> MedicationEventValue? {
        (0..<8).lazy
            .compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: date)) }
            .compactMap { scheduledDose(for: schedule, of: medication, on: $0, calendar: calendar) }
            .first { dose in
                dose.scheduledAt >= date && existing.contains { fills($0, dose, calendar: calendar) } == false
            }
    }

    /// "Next dose 8:00 AM tomorrow". A date, not a weekday, once a week away.
    static func nextDoseText(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
        switch days {
        case ...0: return String(localized: "Next dose \(time)")
        case 1: return String(localized: "Next dose \(time) tomorrow")
        case 2..<7: return String(localized: "Next dose \(time) \(date.formatted(.dateTime.weekday(.wide)))")
        default: return String(localized: "Next dose \(time), \(date.formatted(.dateTime.day().month(.abbreviated)))")
        }
    }

    /// A dose the person can still log. A snoozed dose is not open until its
    /// time passes and `returned` puts it back.
    static func isOpen(_ event: MedicationEventValue) -> Bool {
        switch event.status {
        case .scheduled, .unresolved, .rescheduled: true
        case .taken, .skipped, .snoozed: false
        }
    }

    /// The same dose with a new status. Snoozing keeps the scheduled time and
    /// stores when the dose returns in `resolvedAt`.
    static func resolved(
        _ event: MedicationEventValue,
        as status: MedicationEventStatus,
        at now: Date = Date()
    ) -> MedicationEventValue {
        var updated = event
        updated.status = status
        updated.resolvedAt = switch status {
        case .scheduled, .unresolved: nil
        case .snoozed: now.addingTimeInterval(snoozeInterval)
        case .taken, .skipped, .rescheduled: now
        }
        return updated
    }

    /// An hour after the dose's time, or after now when that has passed too, so
    /// a moved dose is always still ahead.
    static func hourLater(_ event: MedicationEventValue, now: Date = Date()) -> Date {
        let later = event.scheduledAt.addingTimeInterval(60 * 60)
        return later > now ? later : now.addingTimeInterval(60 * 60)
    }

    static func snoozedUntil(_ event: MedicationEventValue) -> Date? {
        event.status == .snoozed ? event.resolvedAt : nil
    }

    /// The dose, due again, once its snooze has passed.
    static func returned(_ event: MedicationEventValue, now: Date) -> MedicationEventValue? {
        guard let until = snoozedUntil(event), until <= now else { return nil }
        return resolved(event, as: .scheduled, at: now)
    }

    /// The remaining count after a dose changes status. `nil` when no count is
    /// set or it does not change.
    static func remaining(
        of medication: MedicationDefinitionValue,
        from old: MedicationEventStatus?,
        to new: MedicationEventStatus
    ) -> Double? {
        guard let count = medication.refillRemaining, (old == .taken) != (new == .taken) else { return nil }
        guard new != .taken else { return max(0, count - 1) }
        return min(medication.refillQuantity ?? .greatestFiniteMagnitude, count + 1)
    }

    private static func scheduledDose(
        for schedule: MedicationScheduleValue,
        of medication: MedicationDefinitionValue,
        on day: Date,
        calendar: Calendar
    ) -> MedicationEventValue? {
        guard schedule.medicationID == medication.id,
              medication.isArchived == false,
              schedule.weekdays.contains(calendar.component(.weekday, from: day)),
              let time = calendar.date(
                  bySettingHour: schedule.windowStartMinutes / 60,
                  minute: schedule.windowStartMinutes % 60,
                  second: 0,
                  of: day
              ),
              medication.startDate.map({ time >= $0 }) ?? true,
              medication.endDate.map({ time <= $0 }) ?? true else { return nil }
        return MedicationEventValue(
            id: doseID(scheduleID: schedule.id, day: day, calendar: calendar),
            medicationID: medication.id,
            scheduledAt: time
        )
    }

    /// The ID holds when a dose is moved or its schedule's time is edited, so
    /// neither can prompt a second dose that day. Doses saved before IDs were
    /// derived match on their time instead.
    private static func fills(
        _ event: MedicationEventValue,
        _ dose: MedicationEventValue,
        calendar: Calendar
    ) -> Bool {
        event.id == dose.id || (
            event.medicationID == dose.medicationID
                && calendar.isDate(event.scheduledAt, equalTo: dose.scheduledAt, toGranularity: .minute)
        )
    }

    /// One ID per schedule and local day, so two screens loading at once write
    /// the same dose instead of two.
    private static func doseID(scheduleID: UUID, day: Date, calendar: Calendar) -> UUID {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let seed = "medication-dose|\(scheduleID.uuidString)|\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        let b = Array(SHA256.hash(data: Data(seed.utf8)).prefix(16))
        return UUID(uuid: (
            b[0], b[1], b[2], b[3], b[4], b[5], (b[6] & 0x0F) | 0x50, b[7],
            (b[8] & 0x3F) | 0x80, b[9], b[10], b[11], b[12], b[13], b[14], b[15]
        ))
    }
}
