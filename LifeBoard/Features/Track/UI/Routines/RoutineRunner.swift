import SwiftUI

/// The routine player: where the run is and when it ends, the current step with
/// its own control, one primary button and a quiet row.
struct RoutineRunner: View {
    let store: TrackFoundationStore
    let run: RoutineRun
    @State private var answer = RoutineStepAnswer()
    @State private var confirmsEnd = false
    @AccessibilityFocusState private var isStepFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    RoutineRunnerHeader(run: run)
                    if let step = run.currentStep {
                        stepCard(step)
                    }
                }
                .padding(20)
                .lifeBoardMotion(.cardReflow, value: run.currentStepID)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color(SemanticColorTokens.foundationCanvas).ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                RoutineRunnerControls(store: store, run: run, response: answer.response(for: run.currentStepID))
            }
            .toolbar { toolbarItems }
            .confirmationDialog("End routine?", isPresented: $confirmsEnd, titleVisibility: .visible) {
                Button("End routine", role: .destructive) { Task { await store.abandonRoutine() } }
                Button("Keep going", role: .cancel) {}
            } message: {
                Text("Finished steps stay in history.")
            }
        }
        .onChange(of: run.currentStepID) { isStepFocused = true }
    }

    private func stepCard(_ step: RoutineStep) -> some View {
        VStack(spacing: 20) {
            RoutineStepReadout(run: run, step: step)
                .accessibilityFocused($isStepFocused)
            RoutineStepAnswerControl(step: step, response: Binding(
                get: { answer.value(for: step.id) },
                set: { answer.set($0, for: step.id) }
            ))
        }
        .id(step.id)
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 240)
        .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
        .transition(stepTransition)
    }

    private var stepTransition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    @ToolbarContentBuilder private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            // Esc keeps the run: it minimizes, it never ends.
            Button("Minimize") { Task { await store.minimizeRoutine() } }
                .keyboardShortcut(.cancelAction)
                .accessibilityHint("Pauses and hides the routine")
                .accessibilityIdentifier("track.routine.minimize")
        }
        ToolbarItem(placement: .primaryAction) {
            Button("End") { confirmsEnd = true }
                .accessibilityIdentifier("track.routine.end")
        }
    }
}

/// "Morning · 2 of 3 · Ends 7:42 AM". The end moves when a step is skipped, given
/// more time or paused, because no step is ever shortened to keep it.
private struct RoutineRunnerHeader: View {
    let run: RoutineRun

    var body: some View {
        ActiveVisibleTimeline(every: 1) { context in
            Text(RoutineRunnerCopy.header(run, at: context.date))
                .font(.lifeboard(.headline))
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("track.routine.header")
    }
}

/// The step's name and, for a timed one, its clock. VoiceOver reads the step,
/// its place and the time left as one element.
private struct RoutineStepReadout: View {
    let run: RoutineRun
    let step: RoutineStep

    var body: some View {
        ActiveVisibleTimeline(every: 1, isActive: isTimer && run.status == .running) { context in
            VStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.largeTitle)
                    .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                Text(step.title)
                    .font(Typography.screenTitle())
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if isTimer {
                    clock(timeLeft: run.currentStepTimeLeft(at: context.date))
                } else if step.plannedDuration > 0 {
                    Text(LifeBoardDuration.text(seconds: step.plannedDuration))
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(RoutineRunnerCopy.spokenStep(run, at: context.date))
        }
        .accessibilityIdentifier("track.routine.step")
    }

    private var isTimer: Bool { step.kind == .timer && step.plannedDuration > 0 }

    private func clock(timeLeft: TimeInterval) -> some View {
        VStack(spacing: 8) {
            Text(RoutineRunnerCopy.clock(timeLeft))
                .font(Typography.screenTitle().monospacedDigit())
                .contentTransition(.numericText(countsDown: true))
            ProgressView(value: max(0, step.plannedDuration - timeLeft), total: max(1, step.plannedDuration))
                .tint(Color(SemanticColorTokens.foundationFocusRing))
        }
    }

    private var symbol: String {
        switch step.kind {
        case .task: "checkmark.circle"
        case .habit: "repeat.circle"
        case .checkIn: "heart.text.square"
        case .timer: "timer"
        case .instruction: "hand.point.up.left"
        case .choice: "point.3.connected.trianglepath.dotted"
        }
    }
}

private struct RoutineRunnerControls: View {
    let store: TrackFoundationStore
    let run: RoutineRun
    let response: String?

    var body: some View {
        VStack(spacing: 12) {
            if run.status == .running {
                Button("Finish step") { advance(response, skip: false) }
                    .buttonStyle(.lifeBoardPrimary)
                    .disabled(run.currentStep?.acceptsAnswer(response) != true)
                    .accessibilityIdentifier("track.routine.done")
                AdaptiveStack(spacing: 8) { quietActions }
            } else {
                Text("Paused")
                    .font(.lifeboard(.support))
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                Button("Resume") { Task { await store.resumeRoutine() } }
                    .buttonStyle(.lifeBoardPrimary)
                    .accessibilityIdentifier("track.routine.unpause")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    @ViewBuilder private var quietActions: some View {
        if run.currentStep?.isSkippable == true { skipButton }
        if (run.currentStep?.plannedDuration ?? 0) > 0 {
            Button("+1 min") { Task { await store.extendRoutineStep() } }
                .buttonStyle(.lifeBoardChip)
                .frame(minHeight: 44)
                .accessibilityLabel("Add 1 minute")
                .accessibilityIdentifier("track.routine.addMinute")
        }
        Button("Pause") { Task { await store.pauseRoutine() } }
            .buttonStyle(.lifeBoardChip)
            .frame(minHeight: 44)
            .accessibilityIdentifier("track.routine.pause")
    }

    /// A tap skips at once. Holding offers a reason for the run's history.
    ///
    /// A button, not a `Menu` with a primary action: the menu kept the width it
    /// had on the step before, so "Skip" was cut once "+1 min" joined the row.
    private var skipButton: some View {
        Button {
            advance(nil, skip: true)
        } label: {
            Text("Skip")
                .fixedSize(horizontal: true, vertical: true)
                .frame(minWidth: 44)
        }
        .buttonStyle(.lifeBoardChip)
        .frame(minHeight: 44)
        .contextMenu {
            Section("Add a reason") { skipReasons }
        }
        .accessibilityHint("Hold to add a reason")
        .accessibilityActions { skipReasons }
        .accessibilityIdentifier("track.routine.skip")
    }

    @ViewBuilder private var skipReasons: some View {
        Button("Not needed today") { advance("Not needed today", skip: true) }
        Button("Not now") { advance("Not now", skip: true) }
        Button("Blocked") { advance("Blocked", skip: true) }
    }

    private func advance(_ response: String?, skip: Bool) {
        Task { await store.advanceRoutine(response: response, skip: skip, expectedRunID: run.id, expectedStepID: run.currentStepID) }
    }
}

enum RoutineRunnerCopy {
    static func header(_ run: RoutineRun, at date: Date) -> String {
        let count = run.versionSnapshot.steps.count
        let place = String(localized: "\(run.versionSnapshot.title) · \(run.currentPosition) of \(count)")
        guard let end = shownEnd(run, at: date) else { return place }
        let time = end.formatted(date: .omitted, time: .shortened)
        return String(localized: "\(place) · Ends \(time)")
    }

    /// The end, only when something times it: a running timer, or a length on
    /// every step still to do. A step without one can take any time.
    private static func shownEnd(_ run: RoutineRun, at date: Date) -> Date? {
        guard let current = run.currentStep else { return nil }
        let remaining = run.versionSnapshot.steps.filter {
            ($0.ordinal, $0.id.uuidString) >= (current.ordinal, current.id.uuidString)
        }
        if remaining.allSatisfy({ $0.plannedDuration > 0 }) { return run.projectedEnd(at: date) }
        return current.kind == .timer ? run.fixedEnd(at: date) : nil
    }

    /// "Stretch, step 2 of 3, 4 minutes, 5 seconds left".
    static func spokenStep(_ run: RoutineRun, at date: Date) -> String {
        guard let step = run.currentStep else { return run.versionSnapshot.title }
        let count = run.versionSnapshot.steps.count
        let place = String(localized: "\(step.title), step \(run.currentPosition) of \(count)")
        guard step.plannedDuration > 0 else { return place }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.minute, .second]
        guard let left = formatter.string(from: run.currentStepTimeLeft(at: date).rounded(.up)) else { return place }
        return String(localized: "\(place), \(left) left")
    }

    static func clock(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded(.up)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
