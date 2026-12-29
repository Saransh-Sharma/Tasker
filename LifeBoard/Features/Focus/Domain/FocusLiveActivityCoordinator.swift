import Foundation
import LifeBoardDomain
import LifeBoardUI
import OSLog
import UserNotifications

enum FocusNotificationFallbackDecision: Equatable {
    case schedule(after: TimeInterval)
    case cancel
}

/// Every running countdown gets an end alert. A Live Activity shows the time
/// left but makes no sound, so relying on it let sessions end unnoticed.
/// A Pomodoro announces its own phases, including the last, so it gets this
/// one only when no phase is left to announce. An alarm set for the end takes
/// its place, so the phone never alerts twice.
enum FocusEndAlertPolicy {
    static func decision(
        for session: FocusSessionV2,
        now: Date,
        notificationsAuthorized: Bool,
        phaseAlerts: [FocusPomodoroNotificationPlan.Alert] = [],
        alarmIsSet: Bool = false
    ) -> FocusNotificationFallbackDecision {
        guard notificationsAuthorized,
              alarmIsSet == false,
              session.state == .running,
              phaseAlerts.isEmpty else { return .cancel }
        let remaining = session.targetDuration - session.focusedDuration(at: now)
        return remaining > 0 ? .schedule(after: remaining) : .cancel
    }
}

/// When each Pomodoro phase of a running session ends, as notifications.
///
/// Phases only advanced while the Focus screen was open, so a session running
/// in the background passed its break silently. Each phase end is scheduled
/// up front, assuming the next phase starts when the last one ends (which is
/// what the in-app auto-advance does); any pause, resume or end reschedules.
enum FocusPomodoroNotificationPlan {
    struct Alert: Equatable {
        let fireDate: Date
        let title: String
        let body: String
    }

    /// The alerts still to come for a session; none unless it is a Pomodoro.
    static func alerts(for companion: FocusSessionCompanion?, now: Date) -> [Alert] {
        guard let companion,
              case let .pomodoro(focus, breakDuration, rounds) = companion.mode,
              let phase = companion.pomodoroPhase else { return [] }
        return alerts(from: phase, focus: focus, breakDuration: breakDuration, rounds: rounds, now: now)
    }

    /// When the whole Pomodoro is over; nil for any other session.
    static func lastPhaseEnd(for companion: FocusSessionCompanion?) -> Date? {
        alerts(for: companion, now: .distantPast).last?.fireDate
    }

    static func alerts(
        from current: FocusPomodoroPhase,
        focus: TimeInterval,
        breakDuration: TimeInterval,
        rounds: Int,
        now: Date
    ) -> [Alert] {
        let totalRounds = max(1, rounds)
        var alerts: [Alert] = []
        var kind = current.kind
        var round = current.round
        var endsAt = current.phaseEndsAt
        // Bounded: two phases per round at most.
        for _ in 0..<(totalRounds * 2) {
            switch kind {
            case .focus:
                alerts.append(.init(
                    fireDate: endsAt,
                    title: String(localized: "Break"),
                    body: String(localized: "Round \(round) of \(totalRounds) done · \(LifeBoardDuration.text(minutes: Int((breakDuration / 60).rounded()))) break")
                ))
                kind = .rest
                endsAt = endsAt.addingTimeInterval(max(0, breakDuration))
            case .rest:
                if round >= totalRounds {
                    alerts.append(.init(
                        fireDate: endsAt,
                        title: String(localized: "Focus done"),
                        body: String(localized: "All \(totalRounds) rounds done")
                    ))
                    return alerts.filter { $0.fireDate > now }
                }
                round += 1
                alerts.append(.init(
                    fireDate: endsAt,
                    title: String(localized: "Back to focus"),
                    body: String(localized: "Round \(round) of \(totalRounds)")
                ))
                kind = .focus
                endsAt = endsAt.addingTimeInterval(max(0, focus))
            }
        }
        return alerts.filter { $0.fireDate > now }
    }
}

extension FocusSessionV2 {
    /// What Resume adds once the planned time is used up.
    public static let extraTime: TimeInterval = 10 * 60

    /// Resuming a finished countdown asks for more time. Without any, the
    /// session was stopped again the moment it started.
    mutating func addTimeIfSpent() {
        if isTargetSpent { targetDuration = focusedDuration() + Self.extraTime }
    }
}

enum FocusStartupRepairPolicy {
    static func commandKind(
        for session: FocusSessionV2,
        companion: FocusSessionCompanion? = nil,
        now: Date
    ) -> FocusSessionCommandKind? {
        guard session.state == .running,
              session.targetDuration > 0,
              now >= plannedEnd(for: session, companion: companion) else { return nil }
        // Reaching zero is a prompt, never an inferred completion. Pausing
        // preserves the exact focused duration and asks the user to Finish,
        // Continue Later, or Abandon when LifeBoard becomes active again.
        return .pause
    }

    /// Pausing "now" counted every hour after the timer ended as focus. The
    /// session stops where it was planned to; Resume adds any extra time.
    ///
    /// A Pomodoro's target is one phase, so it runs on to its last phase end.
    static func plannedEnd(for session: FocusSessionV2, companion: FocusSessionCompanion? = nil) -> Date {
        let targetEnd = session.startedAt.addingTimeInterval(session.accumulatedPauseDuration + session.targetDuration)
        return max(targetEnd, FocusPomodoroNotificationPlan.lastPhaseEnd(for: companion) ?? targetEnd)
    }
}

actor FocusNotificationFallbackCoordinator {
    static let shared = FocusNotificationFallbackCoordinator()
    private let center: UNUserNotificationCenter
    /// The last session synchronized, so a reminder the budget deferred can be rebuilt.
    private var latest: (session: FocusSessionV2, title: String)?
    private let alarm: FocusEndAlarm
    /// The last change to the alarm. The next one waits for it, so a pause
    /// can never be overtaken by the start before it.
    private var alarmChange: Task<Bool, Never>?

    func reschedule() async -> Bool {
        guard let latest else { return false }
        await synchronize(session: latest.session, title: latest.title)
        return true
    }

    init(center: UNUserNotificationCenter = .current(), alarm: FocusEndAlarm = FocusEndAlarm()) {
        self.center = center
        self.alarm = alarm
    }

    /// Turns on "Alarm at end" for a session that has just started.
    func ringAtEnd(of sessionID: UUID) async {
        FocusEndAlarmChoice.turnOn(for: sessionID)
        guard latest?.session.id == sessionID else { return }
        _ = await reschedule()
    }

    /// True when an alarm covers the end of this session.
    private func synchronizeAlarm(for session: FocusSessionV2, title: String, now: Date) async -> Bool {
        guard FocusEndAlarmChoice.isOn(for: session.id) else { return false }
        if session.state == .ended { FocusEndAlarmChoice.clear() }
        return await changeAlarm { await $0.synchronize(session, title: title, now: now) }
    }

    private func changeAlarm(_ change: @escaping @Sendable (FocusEndAlarm) async -> Bool) async -> Bool {
        let previous = alarmChange
        let alarm = alarm
        let next = Task {
            _ = await previous?.value
            return await change(alarm)
        }
        alarmChange = next
        return await next.value
    }

    func synchronize(
        session: FocusSessionV2,
        title: String,
        now: Date = Date()
    ) async {
        latest = (session, title)
        let alarmIsSet = await synchronizeAlarm(for: session, title: title, now: now)
        // A newer change arrived meanwhile and does the rest.
        guard latest?.session == session else { return }
        let settings = await center.notificationSettings()
        let authorized = switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
        let identifier = Self.identifier(for: session.id)
        let phasePrefix = Self.phaseIdentifierPrefix(for: session.id)
        let stalePhases = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(phasePrefix) }
        await NotificationGate.shared.remove(owner: .focus, ids: [identifier] + stalePhases)

        // Pomodoro phase ends are announced whether or not a Live Activity is
        // showing: the activity counts down, it does not alert. Paused or
        // ended sessions get none — the removal above cancelled them.
        var phaseAlerts: [FocusPomodoroNotificationPlan.Alert] = []
        if authorized, session.state == .running {
            let companion = try? await FocusSessionCompanionStore.shared.companion(sessionID: session.id, now: now)
            phaseAlerts = FocusEndAlertPolicy.phaseAlerts(
                FocusPomodoroNotificationPlan.alerts(for: companion, now: now),
                alarmIsSet: alarmIsSet
            )
            await schedule(phaseAlerts, for: session, prefix: phasePrefix, now: now)
        }

        guard case let .schedule(delay) = FocusEndAlertPolicy.decision(
            for: session,
            now: now,
            notificationsAuthorized: authorized,
            phaseAlerts: phaseAlerts,
            alarmIsSet: alarmIsSet
        ) else { return }

        let content = UNMutableNotificationContent()
        content.title = FocusEndFacts.title(title)
        content.body = FocusEndFacts.body(duration: session.targetDuration)
        content.categoryIdentifier = NotificationReplyCategory.focusEnd.identifier
        content.sound = .default
        content.userInfo = Self.userInfo(for: session)
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, delay), repeats: false)
        )
        await NotificationGate.shared.replace(owner: .focus, ids: [identifier], with: [.init(request)])
    }

    private func schedule(
        _ alerts: [FocusPomodoroNotificationPlan.Alert],
        for session: FocusSessionV2,
        prefix: String,
        now: Date
    ) async {
        for (index, alert) in alerts.enumerated() {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            content.userInfo = Self.userInfo(for: session)
            let request = UNNotificationRequest(
                identifier: "\(prefix)\(index)",
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(
                    timeInterval: max(1, alert.fireDate.timeIntervalSince(now)),
                    repeats: false
                )
            )
            await NotificationGate.shared.replace(owner: .focus, ids: [request.identifier], with: [.init(request)])
        }
    }

    /// Carries the session and a route in the same keys `LocalNotificationService`
    /// writes, so a tap lands on the focus session (or its task) instead of
    /// just opening the app.
    private static func userInfo(for session: FocusSessionV2) -> [String: String] {
        var info = [
            "focusSessionID": session.id.uuidString,
            LocalNotificationRequest.UserInfoKey.route: "focus_session:\(session.id.uuidString)"
        ]
        if let taskID = session.taskID {
            info[LocalNotificationRequest.UserInfoKey.taskID] = taskID.uuidString
        }
        return info
    }

    private static func phaseIdentifierPrefix(for sessionID: UUID) -> String {
        "lifeboard.focus.fallback.phase.\(sessionID.uuidString)."
    }

    func cancelAll() async {
        latest = nil
        if let sessionID = FocusEndAlarmChoice.sessionID() {
            FocusEndAlarmChoice.clear()
            _ = await changeAlarm {
                await $0.scheduler.cancel(id: sessionID)
                return false
            }
        }
        await NotificationGate.shared.cancelAll(owner: .focus)
    }

    private static func identifier(for sessionID: UUID) -> String {
        "lifeboard.focus.fallback.\(sessionID.uuidString)"
    }
}

#if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
import ActivityKit

actor FocusLiveActivityCoordinator {
    static let shared = FocusLiveActivityCoordinator()
    private let logger = Logger(subsystem: "com.saransh1337.To-Do-List", category: "FocusLiveActivity")

    @discardableResult
    func synchronize(session: FocusSessionV2, title: String = "Focus session", now: Date = Date()) async -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        // Only a timed session's end depends on its companion, so only it pays
        // for the lookup.
        var companion: FocusSessionCompanion?
        if session.targetDuration > 0 {
            companion = try? await FocusSessionCompanionStore.shared.companion(sessionID: session.id, now: now)
        }
        let state = Self.contentState(for: session, companion: companion, now: now)
        let step = FocusActivityLifecycle.step(for: session, companion: companion, now: now)
        // One that has ended ignores updates, so "+10 min" needs a new one.
        let existing = Activity<FocusActivityAttributes>.activities.first {
            $0.attributes.sessionID == session.id && $0.activityState != .ended && $0.activityState != .dismissed
        }

        let staleDate: Date?
        switch step {
        case .end(let leavesAt):
            let policy: ActivityUIDismissalPolicy = leavesAt.map { .after($0) } ?? .default
            await existing?.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: policy)
            return true
        case .show(let date):
            staleDate = date
        }
        // Going stale is how the widget learns the time ran out while the app
        // was closed.
        let content = ActivityContent(state: state, staleDate: staleDate)

        if let existing {
            await existing.update(content)
            return true
        }

        do {
            _ = try Activity.request(
                attributes: FocusActivityAttributes(sessionID: session.id, title: title),
                content: content,
                pushType: nil
            )
            return true
        } catch {
            logger.error("Live Activity start failed; in-app focus remains authoritative: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    func endOrphanedActivities(except sessionID: UUID?) async {
        for activity in Activity<FocusActivityAttributes>.activities
        where activity.attributes.sessionID != sessionID {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    static func contentState(
        for session: FocusSessionV2,
        companion: FocusSessionCompanion?,
        now: Date
    ) -> FocusActivityAttributes.ContentState {
        let focused = session.focusedDuration(at: now)
        let remaining = max(0, session.targetDuration - focused)
        // A stopwatch has no end, so it must not be given one at zero.
        let isTimed = session.targetDuration > 0
        return .init(
            phase: FocusActivityLifecycle.phase(for: session, companion: companion, now: now),
            remainingDuration: remaining,
            expectedEndAt: session.state == .running && isTimed ? now.addingTimeInterval(remaining) : nil,
            updatedAt: now,
            targetDuration: isTimed ? session.targetDuration : nil,
            focusedDuration: focused
        )
    }
}

enum FocusLiveActivityDeepLink {
    static func command(from url: URL) -> FocusSessionCommand? {
        guard url.scheme?.lowercased() == "lifeboard", url.host?.lowercased() == "focus",
              let sessionID = url.pathComponents.last.flatMap(UUID.init(uuidString:)),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawCommand = components.queryItems?.first(where: { $0.name == "command" })?.value,
              let token = components.queryItems?.first(where: { $0.name == "token" })?.value.flatMap(UUID.init(uuidString:))
        else { return nil }

        let kind: FocusSessionCommandKind
        switch rawCommand {
        case "pause": kind = .pause
        case "resume": kind = .resume
        case "end": kind = .end(.stopped)
        default: return nil
        }
        return FocusSessionCommand(id: token, sessionID: sessionID, kind: kind)
    }
}
#else
actor FocusLiveActivityCoordinator {
    static let shared = FocusLiveActivityCoordinator()
    @discardableResult
    func synchronize(session: FocusSessionV2, title: String = "Focus session", now: Date = Date()) async -> Bool { false }
    func endOrphanedActivities(except sessionID: UUID?) async {}
}

enum FocusLiveActivityDeepLink {
    static func command(from url: URL) -> FocusSessionCommand? { nil }
}
#endif

/// Runs a focus command that arrived from outside the app's own screens — a
/// Live Activity button's intent or a `lifeboard://focus` link — and brings the
/// activity and notification fallback in line with the result.
enum FocusLiveActivityCommandRunner {
    static func run(_ command: FocusSessionCommand, repository: CoreDataPlanningRepository) async throws {
        let before = try await repository.session(id: command.sessionID)
        let session = try await repository.handle(command)
        // The companion's file can't be read while the device is locked; the
        // resume itself is saved and must still reach the activity.
        _ = try? await FocusSessionCompanionStore.shared.resumePhase(from: before, to: session, at: command.occurredAt)
        _ = await FocusLiveActivityCoordinator.shared.synchronize(session: session)
        await FocusNotificationFallbackCoordinator.shared.synchronize(
            session: session,
            title: "Focus session"
        )
        await MainActor.run {
            // Plan and Focus reload what the Lock Screen just changed.
            NotificationCenter.default.post(name: .foundationDomainMaintenanceCommitted, object: nil)
        }
    }

    #if os(iOS) && !targetEnvironment(macCatalyst)
    /// Installed at launch so Live Activity buttons act without opening the app.
    static func installIntentBridge(makeRepository: @escaping @Sendable () -> CoreDataPlanningRepository) {
        FocusLiveActivityIntentBridge.perform = { url in
            guard let command = FocusLiveActivityDeepLink.command(from: url) else { return }
            try? await run(command, repository: makeRepository())
        }
    }
    #endif
}
