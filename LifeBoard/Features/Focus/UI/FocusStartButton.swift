import SwiftUI

/// A tap starts focus on the task at once; a hold opens the options sheet.
/// VoiceOver reaches the sheet through the "Focus options" action.
struct FocusStartButton<Label: View>: View {
    let taskID: UUID?
    let title: String
    let estimate: TimeInterval?
    let timeBlockID: UUID?
    /// Opens the session: the new one, or the one already running.
    let onOpen: (UUID) -> Void
    /// Says so where the button lives.
    let onFailure: () -> Void
    let label: Label

    @Environment(\.focusQuickStart) private var quickStart
    @State private var options: FocusSetupContext?
    @State private var alarm = FocusEndAlarmOption()
    @State private var isStarting = false

    init(
        taskID: UUID?,
        title: String,
        estimate: TimeInterval?,
        timeBlockID: UUID? = nil,
        onOpen: @escaping (UUID) -> Void,
        onFailure: @escaping () -> Void = {},
        @ViewBuilder label: () -> Label
    ) {
        self.taskID = taskID
        self.title = title
        self.estimate = estimate
        self.timeBlockID = timeBlockID
        self.onOpen = onOpen
        self.onFailure = onFailure
        self.label = label()
    }

    var body: some View {
        Button {
            begin(.init(
                taskID: taskID,
                timeBlockID: timeBlockID,
                mode: .countdown(duration: FocusQuickStart.duration(for: estimate))
            ))
        } label: {
            label
        }
        // High priority, so a recognised hold does not also fire the tap.
        .highPriorityGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            Haptic.pick.play()
            showOptions()
        })
        .accessibilityAction(named: Text("Focus options")) { showOptions() }
        .disabled(quickStart == nil || isStarting)
        .sheet(item: $options) { context in
            FocusSetupSheet(
                context: context,
                onCancel: { options = nil },
                onStart: { mode, intention in
                    options = nil
                    begin(
                        .init(taskID: taskID, timeBlockID: timeBlockID, mode: mode, intention: intention),
                        ringsAtEnd: alarm.isOn && mode.initialTargetDuration > 0
                    )
                }
            )
            .environment(\.focusEndAlarmOption, alarm)
        }
        if taskID == nil {
            Button("Focus options", action: showOptions)
                .frame(minHeight: 44)
                .disabled(quickStart == nil || isStarting)
        }
    }

    private func showOptions() {
        // Chosen for one session at a time.
        alarm = FocusEndAlarmOption()
        options = FocusSetupContext(
            taskID: taskID,
            timeBlockID: timeBlockID,
            title: title,
            suggestedDuration: FocusQuickStart.duration(for: estimate)
        )
    }

    private func begin(_ request: FocusSessionStartRequest, ringsAtEnd: Bool = false) {
        guard isStarting == false, let quickStart else { return }
        isStarting = true
        Task { @MainActor in
            let outcome = await quickStart.start(request)
            if ringsAtEnd, case .started(let id) = outcome {
                await FocusNotificationFallbackCoordinator.shared.ringAtEnd(of: id)
            }
            isStarting = false
            guard let sessionID = outcome.sessionID else {
                Haptic.fail.play()
                onFailure()
                return
            }
            Haptic.commit.play()
            onOpen(sessionID)
        }
    }
}
