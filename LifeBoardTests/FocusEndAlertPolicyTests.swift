import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// One session, one alert at its end: the alarm when it was asked for and can
/// ring, the notification otherwise.
final class FocusEndAlertPolicyTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    private func applying(_ kind: FocusSessionCommandKind, to session: FocusSessionV2, atMinute minute: Double) -> FocusSessionV2 {
        FocusSessionStateMachine.applying(.init(sessionID: session.id, kind: kind, occurredAt: at(minute)), to: session)
    }

    private func step(_ session: FocusSessionV2, _ companion: FocusSessionCompanion? = nil, atMinute minute: Double) -> FocusEndAlarmStep? {
        FocusEndAlertPolicy.alarmStep(for: session, companion: companion, isChosen: true, now: at(minute))
    }

    func testAlarmSuppressesNotification() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        XCTAssertEqual(
            FocusEndAlertPolicy.decision(for: session, now: at(5), notificationsAuthorized: true, alarmIsSet: true),
            .cancel
        )
        XCTAssertEqual(
            FocusEndAlertPolicy.decision(for: session, now: at(5), notificationsAuthorized: true, alarmIsSet: false),
            .schedule(after: 1_200)
        )
    }

    func testAlarmFollowsTheSession() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        XCTAssertEqual(step(session, atMinute: 0), .ring(at: at(25)))

        let paused = applying(.pause, to: session, atMinute: 10)
        XCTAssertEqual(step(paused, atMinute: 10), .cancel)
        let resumed = applying(.resume, to: paused, atMinute: 14)
        XCTAssertEqual(step(resumed, atMinute: 14), .ring(at: at(29)))
        let extended = applying(.extend, to: resumed, atMinute: 15)
        XCTAssertEqual(step(extended, atMinute: 15), .ring(at: at(34)))
        XCTAssertEqual(step(applying(.end(.stopped), to: extended, atMinute: 20), atMinute: 20), .cancel)
    }

    func testReachingTheEndLeavesTheAlarmRinging() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        XCTAssertEqual(step(session, atMinute: 25), .leave)
        let spent = applying(.pause, to: session, atMinute: 25)
        XCTAssertEqual(step(spent, atMinute: 25), .leave)
        // "+10 min" rings at the new end; Finish silences it.
        XCTAssertEqual(step(applying(.resume, to: spent, atMinute: 26), atMinute: 26), .ring(at: at(36)))
        XCTAssertEqual(step(applying(.end(.completed), to: spent, atMinute: 26), atMinute: 26), .cancel)
    }

    func testAnUntimedOrUnaskedSessionHasNoAlarm() {
        XCTAssertEqual(step(FocusSessionV2(targetDuration: 0, startedAt: start), atMinute: 1), .cancel)
        XCTAssertNil(FocusEndAlertPolicy.alarmStep(
            for: FocusSessionV2(targetDuration: 1_500, startedAt: start), companion: nil, isChosen: false, now: start
        ))
    }

    func testPomodoroRingsOnceAtItsLastPhase() {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        let companion = FocusSessionCompanion(
            sessionID: session.id,
            mode: .pomodoro(focus: 1_500, breakDuration: 300, rounds: 2),
            pomodoroPhase: FocusPomodoroPhase(phaseStartedAt: start, phaseEndsAt: at(25))
        )
        XCTAssertEqual(step(session, companion, atMinute: 1), .ring(at: at(60)))

        let alerts = FocusPomodoroNotificationPlan.alerts(for: companion, now: at(1))
        XCTAssertEqual(alerts.count, 4)
        XCTAssertEqual(FocusEndAlertPolicy.phaseAlerts(alerts, alarmIsSet: true), Array(alerts.prefix(3)))
        XCTAssertEqual(FocusEndAlertPolicy.phaseAlerts(alerts, alarmIsSet: false), alerts)

        // It ends itself at the last phase, which must not silence the alarm.
        XCTAssertEqual(step(applying(.end(.completed), to: session, atMinute: 60), companion, atMinute: 60), .leave)
        XCTAssertEqual(step(applying(.end(.completed), to: session, atMinute: 40), companion, atMinute: 40), .cancel)
    }

    // MARK: The alarm itself

    func testAlarmIsMovedOnceAndCancelled() async {
        let alarms = FakeFocusAlarms(access: .allowed)
        let alarm = FocusEndAlarm(scheduler: alarms, companion: { _, _ in nil })
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)

        let isSet = await alarm.synchronize(session, title: "Draft budget", now: start)
        XCTAssertTrue(isSet)
        // Two callers report the same change.
        _ = await alarm.synchronize(session, title: "Draft budget", now: start)
        var dates = await alarms.scheduled
        XCTAssertEqual(dates, [at(25)])

        let extended = applying(.extend, to: session, atMinute: 5)
        _ = await alarm.synchronize(extended, title: "Draft budget", now: at(5))
        dates = await alarms.scheduled
        XCTAssertEqual(dates, [at(25), at(30)])

        let paused = applying(.pause, to: extended, atMinute: 6)
        let isSetWhilePaused = await alarm.synchronize(paused, title: "Draft budget", now: at(6))
        XCTAssertFalse(isSetWhilePaused)
        let pending = await alarms.fireDate(of: session.id)
        XCTAssertNil(pending)
    }

    func testNotificationTakesOverWhenTheAlarmCannotRing() async {
        let session = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        let refused = FocusEndAlarm(scheduler: FakeFocusAlarms(access: .denied), companion: { _, _ in nil })
        let full = FocusEndAlarm(scheduler: FakeFocusAlarms(access: .allowed, isFull: true), companion: { _, _ in nil })
        let locked = FocusEndAlarm(
            scheduler: FakeFocusAlarms(access: .allowed), companion: { _, _ in throw FakeFocusAlarms.Full() }
        )
        for alarm in [refused, full, locked] {
            let isSet = await alarm.synchronize(session, title: "Draft budget", now: start)
            XCTAssertFalse(isSet)
        }
    }

    // MARK: The option

    @MainActor
    func testTheOptionAsksOnlyWhenTurnedOn() async {
        let alarms = FakeFocusAlarms(access: .notAsked, answer: .allowed)
        let option = FocusEndAlarmOption(alarms: alarms)
        XCTAssertFalse(option.isOn)
        var requests = await alarms.requests
        XCTAssertEqual(requests, 0)

        await option.set(true)
        XCTAssertTrue(option.isOn)
        XCTAssertNil(option.problem)
        requests = await alarms.requests
        XCTAssertEqual(requests, 1)
    }

    @MainActor
    func testTheOptionTurnsItselfOffWhenDenied() async {
        let option = FocusEndAlarmOption(alarms: FakeFocusAlarms(access: .notAsked, answer: .denied))
        await option.set(true)
        XCTAssertFalse(option.isOn)
        XCTAssertEqual(option.problem, .denied)
    }

    func testTheChoiceBelongsToOneSession() throws {
        let suite = "FocusEndAlertPolicyTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID()
        FocusEndAlarmChoice.turnOn(for: id, defaults: defaults)
        XCTAssertTrue(FocusEndAlarmChoice.isOn(for: id, defaults: defaults))
        XCTAssertFalse(FocusEndAlarmChoice.isOn(for: UUID(), defaults: defaults))
        FocusEndAlarmChoice.clear(defaults: defaults)
        XCTAssertNil(FocusEndAlarmChoice.sessionID(defaults: defaults))
    }
}

private actor FakeFocusAlarms: FocusAlarmScheduling {
    struct Full: Error {}

    nonisolated let isAvailable = true
    private(set) var scheduled: [Date] = []
    private(set) var requests = 0
    private var current: FocusAlarmAccess
    private let answer: FocusAlarmAccess
    private let isFull: Bool
    private var pending: [UUID: Date] = [:]

    init(access: FocusAlarmAccess, answer: FocusAlarmAccess = .denied, isFull: Bool = false) {
        current = access
        self.answer = answer
        self.isFull = isFull
    }

    func access() async -> FocusAlarmAccess { current }

    func requestAccess() async throws -> FocusAlarmAccess {
        requests += 1
        current = answer
        return answer
    }

    func fireDate(of id: UUID) async -> Date? { pending[id] }

    func schedule(id: UUID, at date: Date, title: String, fact: String) async throws {
        if isFull { throw Full() }
        scheduled.append(date)
        pending[id] = date
    }

    func cancel(id: UUID) async { pending[id] = nil }
}
