import Foundation

/// Where the platform has no alarms.
struct NoFocusAlarms: FocusAlarmScheduling {
    var isAvailable: Bool { false }
    func access() async -> FocusAlarmAccess { .denied }
    func requestAccess() async throws -> FocusAlarmAccess { .denied }
    func fireDate(of id: UUID) async -> Date? { nil }
    func schedule(id: UUID, at date: Date, title: String, fact: String) async throws {}
    func cancel(id: UUID) async {}
}

// AlarmKit's module exists for Catalyst, but every type in it is unavailable.
#if canImport(AlarmKit) && !targetEnvironment(macCatalyst)
import ActivityKit
@preconcurrency import AlarmKit
import LifeBoardTokens
import SwiftUI

enum FocusAlarmSystem {
    static let scheduler: any FocusAlarmScheduling = AlarmKitFocusAlarms()
}

private struct FocusAlarmMetadata: AlarmMetadata {}

/// A fixed-time alarm with no countdown of its own: the Live Activity already
/// counts down, and AlarmKit's countdown would need a second widget.
private struct AlarmKitFocusAlarms: FocusAlarmScheduling {
    var isAvailable: Bool { true }

    func access() async -> FocusAlarmAccess {
        Self.access(AlarmManager.shared.authorizationState)
    }

    func requestAccess() async throws -> FocusAlarmAccess {
        Self.access(try await AlarmManager.shared.requestAuthorization())
    }

    func fireDate(of id: UUID) async -> Date? {
        guard case .fixed(let date)? = Self.alarm(id)?.schedule else { return nil }
        return date
    }

    func schedule(id: UUID, at date: Date, title: String, fact: String) async throws {
        let attributes = AlarmAttributes<FocusAlarmMetadata>(
            presentation: AlarmPresentation(alert: Self.alert(title: "\(title) · \(fact)")),
            tintColor: Color.lifeboard(.actionPrimary)
        )
        _ = try await AlarmManager.shared.schedule(
            id: id,
            configuration: .alarm(schedule: .fixed(date), attributes: attributes)
        )
    }

    func cancel(id: UUID) async {
        guard let alarm = Self.alarm(id) else { return }
        do {
            if alarm.state == .alerting {
                try AlarmManager.shared.stop(id: id)
            } else {
                try AlarmManager.shared.cancel(id: id)
            }
        } catch {
            logError(event: "focus_alarm_not_cancelled", message: "Could not cancel the focus alarm", fields: ["error": String(describing: error)])
        }
    }

    private static func alarm(_ id: UUID) -> Alarm? {
        (try? AlarmManager.shared.alarms)?.first { $0.id == id }
    }

    private static func alert(title: LocalizedStringResource) -> AlarmPresentation.Alert {
        if #available(iOS 26.1, *) { return AlarmPresentation.Alert(title: title) }
        return AlarmPresentation.Alert(
            title: title,
            stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill")
        )
    }

    private static func access(_ state: AlarmManager.AuthorizationState) -> FocusAlarmAccess {
        switch state {
        case .notDetermined: .notAsked
        case .authorized: .allowed
        case .denied: .denied
        @unknown default: .denied
        }
    }
}
#else
enum FocusAlarmSystem {
    static let scheduler: any FocusAlarmScheduling = NoFocusAlarms()
}
#endif
