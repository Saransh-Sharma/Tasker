import Foundation

enum FocusAlarmAccess: Equatable, Sendable {
    case notAsked
    case allowed
    case denied
}

/// The system's alarms, behind a seam so the rules can be tested without them.
protocol FocusAlarmScheduling: Sendable {
    /// False where the platform has no alarms; the option is then not offered.
    var isAvailable: Bool { get }
    func access() async -> FocusAlarmAccess
    func requestAccess() async throws -> FocusAlarmAccess
    /// When the alarm is due, or nil when there is none.
    func fireDate(of id: UUID) async -> Date?
    func schedule(id: UUID, at date: Date, title: String, fact: String) async throws
    /// Also silences one that is ringing.
    func cancel(id: UUID) async
}

/// Whether the running session was started with "Alarm at end". Kept for the
/// latest session only, and across a relaunch.
enum FocusEndAlarmChoice {
    private static let key = "lifeboard.focus.endAlarm.v1"

    static func sessionID(defaults: UserDefaults = .standard) -> UUID? {
        defaults.string(forKey: key).flatMap(UUID.init(uuidString:))
    }

    static func isOn(for sessionID: UUID, defaults: UserDefaults = .standard) -> Bool {
        self.sessionID(defaults: defaults) == sessionID
    }

    static func turnOn(for sessionID: UUID, defaults: UserDefaults = .standard) {
        defaults.set(sessionID.uuidString, forKey: key)
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

/// Keeps one session's alarm in line with the session. The alarm carries the
/// session's own ID, so nothing else has to remember it.
struct FocusEndAlarm: Sendable {
    typealias CompanionReader = @Sendable (UUID, Date) async throws -> FocusSessionCompanion?

    let scheduler: any FocusAlarmScheduling
    let companion: CompanionReader

    init(
        scheduler: any FocusAlarmScheduling = FocusAlarmSystem.scheduler,
        companion: @escaping CompanionReader = { try await FocusSessionCompanionStore.shared.companion(sessionID: $0, now: $1) }
    ) {
        self.scheduler = scheduler
        self.companion = companion
    }

    /// True when the alarm covers this session's end, so nothing else should
    /// alert for it. Ask only for a session that has the option on.
    func synchronize(_ session: FocusSessionV2, title: String, now: Date) async -> Bool {
        let known: FocusSessionCompanion?
        do {
            known = try await companion(session.id, now)
        } catch {
            // Its file is locked with the phone. Without it a Pomodoro's end
            // is unknown, so the ordinary notification takes over.
            logError(event: "focus_alarm_companion_unread", message: "Could not read the focus session's mode", fields: ["error": String(describing: error)])
            await scheduler.cancel(id: session.id)
            return false
        }
        switch FocusEndAlertPolicy.alarmStep(for: session, companion: known, isChosen: true, now: now) {
        case .ring(let date):
            let lastPhase = FocusPomodoroNotificationPlan.alerts(for: known, now: now).last
            return await ring(
                session.id,
                at: date,
                title: FocusEndFacts.title(title),
                fact: lastPhase?.body ?? FocusEndFacts.body(duration: session.targetDuration)
            )
        case .leave:
            return true
        case .cancel, nil:
            await scheduler.cancel(id: session.id)
            return false
        }
    }

    private func ring(_ id: UUID, at date: Date, title: String, fact: String) async -> Bool {
        guard await scheduler.access() == .allowed else {
            await scheduler.cancel(id: id)
            return false
        }
        // Several callers synchronize the same change; the first one is enough.
        if let pending = await scheduler.fireDate(of: id), abs(pending.timeIntervalSince(date)) < 1 { return true }
        await scheduler.cancel(id: id)
        do {
            try await scheduler.schedule(id: id, at: date, title: title, fact: fact)
            return true
        } catch {
            logError(event: "focus_alarm_not_set", message: "Could not set the focus alarm", fields: ["error": String(describing: error)])
            return false
        }
    }
}
