import Foundation
import UserNotifications

/// One routine's reminder: its name, then "3 steps · 12 min".
struct RoutineReminder: Equatable, Sendable {
    let routineID: UUID
    let title: String
    let body: String
    let minutes: Int
    /// Nil fires every day.
    let weekday: Int?
    /// Set for a reminder that fires once.
    var date: Date?

    var identifier: String {
        let slot = date == nil ? weekday.map(String.init) ?? "daily" : "next"
        return "lifeboard.routine.\(routineID.uuidString).\(slot)"
    }

    /// A routine reminds at its own time, once on each of its days. One for any
    /// time of day, archived or without a reminder time has none.
    ///
    /// A repeating trigger cannot leave out one day. Once a routine is run
    /// before its time, that weekday gets a single reminder for next week, and
    /// goes back to repeating at the first load after today's time.
    static func all(
        routines: [RoutineDefinition],
        schedules: [RoutineSchedule],
        runs: [RoutineRun] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [RoutineReminder] {
        routines.flatMap { routine -> [RoutineReminder] in
            guard routine.isArchived == false,
                  let schedule = schedules.first(where: { $0.routineID == routine.id }),
                  schedule.isEnabled, schedule.daypart != nil,
                  let minutes = schedule.reminderTimeMinutes, (0..<1_440).contains(minutes) else { return [] }
            // Pending notifications are limited: one daily trigger, not seven.
            let days = schedule.weekdays.intersection(1...7)
            let weekdays: [Int?] = days.count == 7 ? [nil] : days.sorted()
            func reminder(weekday: Int?, date: Date? = nil) -> RoutineReminder {
                RoutineReminder(
                    routineID: routine.id, title: routine.title, body: routine.factLine,
                    minutes: minutes, weekday: weekday, date: date
                )
            }
            let today = calendar.component(.weekday, from: now)
            guard days.contains(today),
                  runs.contains(where: { $0.routineID == routine.id && $0.counts(on: now, calendar: calendar) }),
                  let time = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: now),
                  time > now,
                  let next = calendar.date(byAdding: .day, value: 7, to: time)
            else { return weekdays.map { reminder(weekday: $0) } }
            return days.subtracting([today]).sorted().map { reminder(weekday: $0) }
                + [reminder(weekday: today, date: next)]
        }
    }

    var notification: GatedNotification {
        let content = UNMutableNotificationContent()
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        content.title = name.isEmpty ? String(localized: "Routine") : name
        content.threadIdentifier = "lifeboard.routines"
        content.body = body
        content.sound = .default
        content.userInfo = ["routineID": routineID.uuidString]
        let components = date.map { Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: $0) }
            ?? DateComponents(hour: minutes / 60, minute: minutes % 60, weekday: weekday)
        return GatedNotification(
            identifier: identifier,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: date == nil)
        )
    }
}

/// Keeps the pending routine reminders equal to the saved routines. Every Track
/// store calls it after a load, so an edit, an archive, a delete, a finished run
/// or a change from another device all arrive the same way.
@MainActor
final class RoutineReminderScheduler {
    static let shared = RoutineReminderScheduler(gate: .shared) {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return [.authorized, .provisional, .ephemeral].contains(status)
    }

    private let gate: NotificationGate
    private let isAllowed: @Sendable () async -> Bool
    private var refresh: (() -> [RoutineReminder])?
    private var latest: [RoutineReminder]?
    private var scheduled: [RoutineReminder]?

    init(gate: NotificationGate, isAllowed: @escaping @Sendable () async -> Bool) {
        self.gate = gate
        self.isAllowed = isAllowed
    }

    func synchronize(
        routines: [RoutineDefinition],
        schedules: [RoutineSchedule],
        runs: [RoutineRun],
        now: @escaping () -> Date = { Date() }
    ) async {
        let refresh = { RoutineReminder.all(routines: routines, schedules: schedules, runs: runs, now: now()) }
        self.refresh = refresh
        let wanted = refresh()
        latest = wanted
        guard wanted != scheduled else { return }
        await schedule(wanted)
    }

    /// Schedules again once there is room; false before Track has loaded.
    func reschedule() async -> Bool {
        guard let wanted = refresh?() else { return false }
        latest = wanted
        await schedule(wanted)
        return true
    }

    private func schedule(_ wanted: [RoutineReminder]) async {
        scheduled = nil
        let allowed = await isAllowed()
        // A later change is already on its way.
        guard wanted == latest else { return }
        await gate.replace(owner: .routines, with: allowed ? wanted.map(\.notification) : [])
        // Without permission nothing is pending, so the next load tries again.
        if wanted == latest, allowed || wanted.isEmpty { scheduled = wanted }
    }
}
