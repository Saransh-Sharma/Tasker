import LifeBoardDomain
import UIKit
import UserNotifications

/// Reminders stop after three unopened days, with one last note.
///
/// Start the day, Close the day and work from earlier are only ever scheduled
/// up to three days ahead, so they stop by themselves. Habit and tracker
/// reminders repeat for ever; these are the ones this pauses. Medicines, focus,
/// fasting and a reminder set on a task keep going.
enum ReminderPausePolicy {
    static let unopenedDays = 3
    static let noteID = "lifeboard.reminderPause.note"
    static let noteHour = 10
    static let pausedOwners: Set<NotificationOwner> = [.habits, .trackers]

    struct Plan {
        /// Per owner: the requests to take out, and dated ones to put in.
        var changes: [NotificationOwner: (removed: [String], added: [GatedNotification])] = [:]
        var note: GatedNotification?
    }

    /// Midnight after the third full day without the app.
    static func pauseStart(leftAt: Date, calendar: Calendar = .current) -> Date {
        let left = calendar.startOfDay(for: leftAt)
        return calendar.date(byAdding: .day, value: unopenedDays + 1, to: left) ?? left
    }

    /// A repeating trigger cannot end by itself, so it is swapped for one
    /// request per occurrence before the pause. `nil` when nothing would pause.
    static func plan(
        pending: [GatedNotification], leftAt: Date, now: Date, calendar: Calendar = .current
    ) -> Plan? {
        let pause = pauseStart(leftAt: leftAt, calendar: calendar)
        var plan = Plan()
        for notification in pending {
            let known = notification.budgetRequest(now: now)
            guard pausedOwners.contains(known.owner) else { continue }
            if known.repeats {
                guard let dated = occurrences(of: notification, after: now, before: pause, calendar: calendar) else { continue }
                plan.changes[known.owner, default: ([], [])].removed.append(known.id)
                plan.changes[known.owner, default: ([], [])].added += dated
            } else if (known.fireDate ?? .distantPast) >= pause {
                plan.changes[known.owner, default: ([], [])].removed.append(known.id)
            }
        }
        guard plan.changes.isEmpty == false else { return nil }
        plan.note = note(at: pause, now: now, calendar: calendar)
        return plan
    }

    /// The identifiers are ones the owner already clears when it schedules
    /// again: the same one for a weekday, and `….daily` becomes `….{weekday}`.
    /// The window is shorter than a week, so no weekday comes twice.
    private static func occurrences(
        of notification: GatedNotification, after now: Date, before pause: Date, calendar: Calendar
    ) -> [GatedNotification]? {
        guard let trigger = notification.request.trigger as? UNCalendarNotificationTrigger else { return nil }
        let id = notification.request.identifier
        let isWeekly = trigger.dateComponents.weekday != nil
        guard isWeekly || id.hasSuffix(".daily") else { return nil }
        var dated: [GatedNotification] = []
        var from = now
        while let date = calendar.nextDate(after: from, matching: trigger.dateComponents, matchingPolicy: .nextTime),
              date < pause {
            let weekday = calendar.component(.weekday, from: date)
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            dated.append(GatedNotification(
                identifier: isWeekly ? id : String(id.dropLast("daily".count)) + String(weekday),
                content: notification.request.content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            ))
            from = date
        }
        return dated
    }

    private static func note(at pause: Date, now: Date, calendar: Calendar) -> GatedNotification? {
        guard let date = calendar.date(bySettingHour: noteHour, minute: 0, second: 0, of: pause), date > now else { return nil }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Reminders paused")
        content.body = String(localized: "Open LifeBoard to resume habit and tracker reminders.")
        content.threadIdentifier = "lifeboard.reminders"
        content.interruptionLevel = .passive
        content.userInfo = [LocalNotificationRequest.UserInfoKey.route: NotificationRoute.homeToday(taskID: nil).payload]
        return GatedNotification(
            identifier: noteID,
            content: content,
            trigger: UNCalendarNotificationTrigger(
                dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date), repeats: false
            )
        )
    }
}

/// Applies the pause when the app is left and takes it back when it is opened.
/// Work runs in the order it was asked for.
actor ReminderPause {
    /// When the app was left with the pause in place; `nil` when it is not.
    struct Record: Sendable {
        var load: @Sendable () -> Date?
        var save: @Sendable (Date?) -> Void

        private static let defaultsKey = "lifeboard.reminderPause.leftAt.v1"
        static let standard = Record(
            load: { UserDefaults.standard.object(forKey: defaultsKey) as? Date },
            save: { UserDefaults.standard.set($0, forKey: defaultsKey) }
        )
    }

    static let shared = ReminderPause(gate: .shared, record: .standard, reschedule: {
        for owner in ReminderPausePolicy.pausedOwners {
            guard let refill = NotificationRefills.live[owner] else { continue }
            if await refill() == false { return false }
        }
        return true
    })

    private let gate: NotificationGate
    private let record: Record
    /// Puts every paused owner's reminders back; false when it cannot yet.
    private let reschedule: @Sendable () async -> Bool
    private var tail: Task<Void, Never>?

    init(gate: NotificationGate, record: Record, reschedule: @escaping @Sendable () async -> Bool) {
        self.gate = gate
        self.record = record
        self.reschedule = reschedule
    }

    func appLeft(at now: Date = Date()) async {
        await run { await self.pause(leftAt: now, now: now) }
    }

    /// Something scheduled a habit again while the app was away: a background
    /// launch, or a habit logged from a widget.
    func appStillAway(now: Date = Date()) async {
        await run {
            guard let leftAt = self.record.load() else { return }
            await self.pause(leftAt: leftAt, now: now)
        }
    }

    func appOpened() async {
        await run {
            guard self.record.load() != nil else { return }
            await self.gate.remove(owner: .other, ids: [ReminderPausePolicy.noteID])
            // Kept on failure, so the next opening tries again.
            if await self.reschedule() { self.record.save(nil) }
        }
    }

    private func pause(leftAt: Date, now: Date) async {
        guard let plan = ReminderPausePolicy.plan(pending: await pending(), leftAt: leftAt, now: now) else { return }
        // Saved first: a change cut short must still be undone on return.
        record.save(leftAt)
        for (owner, change) in plan.changes {
            await gate.replace(owner: owner, ids: change.removed, with: change.added)
        }
        if let note = plan.note {
            await gate.replace(owner: .other, ids: [ReminderPausePolicy.noteID], with: [note])
        }
    }

    private func pending() async -> [GatedNotification] {
        await withCheckedContinuation { continuation in
            gate.pendingRequests { continuation.resume(returning: $0.map { GatedNotification($0) }) }
        }
    }

    private func run(_ work: @escaping @Sendable () async -> Void) async {
        let previous = tail
        let task = Task {
            _ = await previous?.value
            await work()
        }
        tail = task
        await task.value
    }
}

// MARK: - App lifecycle

extension ReminderPause {
    /// Call once at launch. The observers live as long as the app.
    @MainActor
    static func startObserving() {
        let center = NotificationCenter.default
        _ = center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { inBackgroundTime { await shared.appLeft() } }
        }
        _ = center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { await shared.appOpened() }
        }
        _ = center.addObserver(forName: .homeHabitMutation, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { pauseAgainIfAway() }
        }
        pauseAgainIfAway()
    }

    @MainActor
    private static func pauseAgainIfAway() {
        guard UIApplication.shared.applicationState == .background else { return }
        inBackgroundTime {
            // Habits schedule themselves on the same event; let them finish.
            try? await Task.sleep(for: .seconds(3))
            await shared.appStillAway()
        }
    }

    /// Asks iOS not to suspend the app before the work is done.
    @MainActor
    private static func inBackgroundTime(_ work: @escaping @Sendable () async -> Void) {
        let time = BackgroundTime()
        time.id = UIApplication.shared.beginBackgroundTask(withName: "ReminderPause") { time.end() }
        Task { @MainActor in
            await work()
            time.end()
        }
    }

    @MainActor
    private final class BackgroundTime {
        var id = UIBackgroundTaskIdentifier.invalid

        func end() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
    }
}
