import Observation
import SwiftUI

/// "Alarm at end" for one session about to start. Off until it is turned on,
/// which is also the only moment the system is asked for permission.
@MainActor
@Observable
final class FocusEndAlarmOption {
    enum Problem: Equatable {
        case denied
        case failed
    }

    private(set) var isOn = false
    private(set) var problem: Problem?
    private let alarms: any FocusAlarmScheduling

    init(alarms: any FocusAlarmScheduling = FocusAlarmSystem.scheduler) {
        self.alarms = alarms
    }

    var isAvailable: Bool { alarms.isAvailable }

    /// Turns itself off again when alarms are not allowed.
    func set(_ wantsAlarm: Bool) async {
        isOn = wantsAlarm
        problem = nil
        guard wantsAlarm else { return }
        let access = try? await alarms.requestAccess()
        // Turned off while the system was asking.
        guard isOn, access != .allowed else { return }
        isOn = false
        problem = access == .denied ? .denied : .failed
    }
}

extension EnvironmentValues {
    /// Set by whoever presents the focus options. Nil hides "Alarm at end".
    @Entry var focusEndAlarmOption: FocusEndAlarmOption? = nil
}
