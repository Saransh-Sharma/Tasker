import SwiftUI
import UIKit

/// The running focus session: dial, transport controls, and the end-of-session
/// confirmation that appears inline rather than as a sheet.
struct PlanActiveFocusCard: View {
    let store: PlanStore
    let session: FocusSessionV2
    @Binding var pendingFocusEndOutcome: FocusCompletionOutcome?

    private var isTimeUp: Bool { session.isTimeUp(companion: store.focusCompanion) }

    private var headline: String {
        if isTimeUp { return session.timeUpSummary }
        return session.state == .paused ? String(localized: "Focus paused") : String(localized: "Focus in progress")
    }

    private var headlineSymbol: String {
        if isTimeUp { return "checkmark.circle.fill" }
        return session.state == .paused ? "pause.circle.fill" : "timer"
    }

    private var dialState: String {
        if isTimeUp { return String(localized: "Focus done") }
        return session.state == .paused ? String(localized: "Paused") : String(localized: "In focus")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(headline, systemImage: headlineSymbol)
                .font(.headline)

            if let companion = store.focusCompanion {
                HStack {
                    Text(modeLabel(companion.mode))
                    if let phase = companion.pomodoroPhase,
                       case let .pomodoro(_, _, rounds) = companion.mode {
                        Text("· \(phase.kind == .focus ? "Focus" : "Rest") \(phase.round) of \(rounds)")
                    }
                }
                .font(.caption)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                if companion.intention.isEmpty == false {
                    Text(companion.intention)
                        .font(.subheadline)
                }
            }

            dial
                .frame(maxWidth: 246)
                .frame(maxWidth: .infinity)

            HStack(spacing: 12) {
                Group {
                    if isTimeUp {
                        Button("Finish", systemImage: "checkmark") { pendingFocusEndOutcome = .completed }
                            .buttonStyle(.lifeBoardPrimaryCompact)
                    } else if session.state == .paused {
                        Button("Resume", systemImage: "play.fill") { Task { await store.resumeFocus() } }
                            .buttonStyle(.lifeBoardPrimaryCompact)
                    } else {
                        Button("Pause", systemImage: "pause.fill") { Task { await store.pauseFocus() } }
                            .buttonStyle(.lifeBoardPrimaryCompact)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 48)

                Menu("More", systemImage: "ellipsis.circle") {
                    if store.focusCompanion?.pomodoroPhase != nil {
                        Button("Next phase", systemImage: "forward.end.fill") {
                            Task { await store.advancePomodoro() }
                        }
                    }
                    Menu("Log interruption", systemImage: "bell.slash") {
                        Button("Call or message") {
                            Task { await store.recordInterruption(reason: "Call or message") }
                        }
                        Button("Someone needed me") {
                            Task { await store.recordInterruption(reason: "Someone needed me") }
                        }
                        Button("Lost focus") {
                            Task { await store.recordInterruption(reason: "Lost focus") }
                        }
                    }
                    Divider()
                    Button("Finish focus", systemImage: "checkmark.circle") {
                        pendingFocusEndOutcome = .completed
                    }
                    Button("Continue later", systemImage: "clock.arrow.circlepath") {
                        pendingFocusEndOutcome = .continueLater
                    }
                    Button("Abandon focus", systemImage: "xmark.circle", role: .destructive) {
                        pendingFocusEndOutcome = .abandoned
                    }
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
                .accessibilityIdentifier("plan.focus.more")
            }

            if session.canAddTime(companion: store.focusCompanion), pendingFocusEndOutcome == nil {
                Button(FocusSessionV2.moreTimeTitle) { Task { await store.resumeFocus() } }
                    .buttonStyle(.lifeBoardChip)
                    .accessibilityIdentifier("plan.focus.moreTime")
            }

            if let outcome = pendingFocusEndOutcome {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(endPrompt(outcome))
                            .font(.subheadline)
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        Spacer(minLength: 8)
                        Button("Cancel") { pendingFocusEndOutcome = nil }
                            .font(.subheadline.weight(.semibold))
                    }
                    CommitControl(
                        title: endTitle(outcome),
                        runningTitle: String(localized: "Ending…"),
                        successTitle: String(localized: "Saved"),
                        phase: store.focusCommitPhase
                    ) {
                        Task { await store.endFocus(outcome: outcome) }
                    }
                    .accessibilityIdentifier("plan.focus.commit")
                }
                .padding(12)
                .lifeBoardClaySurface(.well, cornerRadius: Radius.row)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
            }
        }
        .homeAmbientArtwork(.focusNow)
        .foundationClayCard(floating: true)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .stroke(Color(SemanticColorTokens.foundationFocusRing).opacity(0.25), lineWidth: 1)
        }
        .lifeBoardMotion(.contentInsertion, value: pendingFocusEndOutcome)
        .accessibilityIdentifier("plan.activeFocus")
    }

    @ViewBuilder
    private var dial: some View {
        ActiveVisibleTimeline(every: 1) { context in
            let display = clockDisplay(at: context.date)
            let pausedSuffix = session.state == .paused ? ", paused" : ""
            FocusDial(
                progress: progress(at: context.date),
                isPaused: session.state == .paused,
                accessibilityValue: isTimeUp ? session.timeUpSummary : display.label + pausedSuffix
            ) {
                VStack(spacing: 5) {
                    if isTimeUp {
                        Text(session.focusedTimeText)
                            .font(Typography.screenTitle().weight(.bold))
                            .multilineTextAlignment(.center)
                    } else if case .openEnded? = store.focusCompanion?.mode {
                        Text("No timer")
                            .font(.headline)
                            .multilineTextAlignment(.center)
                    } else {
                        Text(PlanSectionCopy.duration(display.value))
                            .font(Typography.screenTitle().weight(.bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    Text(dialState)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
            }
        }
    }

    private func progress(at date: Date) -> Double? {
        switch store.focusCompanion?.mode {
        case .countdown:
            guard session.targetDuration > 0 else { return nil }
            return FocusDialMetrics.elapsedFraction(
                totalDuration: session.targetDuration,
                remainingDuration: session.targetDuration - session.focusedDuration(at: date)
            )
        case .pomodoro:
            guard let phase = store.focusCompanion?.pomodoroPhase else { return nil }
            let duration = phase.phaseEndsAt.timeIntervalSince(phase.phaseStartedAt)
            guard duration > 0 else { return 1 }
            return FocusDialMetrics.elapsedFraction(
                totalDuration: duration,
                remainingDuration: phase.phaseEndsAt.timeIntervalSince(date)
            )
        case .stopwatch, .openEnded, .none:
            return nil
        }
    }

    private func clockDisplay(at date: Date) -> (value: TimeInterval, label: String) {
        switch store.focusCompanion?.mode {
        case .countdown:
            let value = max(0, session.targetDuration - session.focusedDuration(at: date))
            return (
                value,
                value == 0 ? String(localized: "Time’s up") : String(localized: "\(PlanSectionCopy.duration(value)) left")
            )
        case .pomodoro:
            let value = max(
                0,
                (store.focusCompanion?.pomodoroPhase?.phaseEndsAt ?? date).timeIntervalSince(date)
            )
            return (
                value,
                value == 0 ? String(localized: "Phase done") : String(localized: "\(PlanSectionCopy.duration(value)) left in phase")
            )
        case .stopwatch, .none:
            let value = session.focusedDuration(at: date)
            return (value, String(localized: "\(PlanSectionCopy.duration(value)) elapsed"))
        case .openEnded:
            return (0, String(localized: "Open-ended focus"))
        }
    }

    private func endTitle(_ outcome: FocusCompletionOutcome) -> String {
        switch outcome {
        case .completed: String(localized: "Finish focus")
        case .continueLater, .intentionallyDeferred: String(localized: "Save for later")
        case .abandoned: String(localized: "Abandon focus")
        case .stopped, .interrupted: String(localized: "End focus")
        }
    }

    private func endPrompt(_ outcome: FocusCompletionOutcome) -> String {
        switch outcome {
        case .completed: String(localized: "Finish this session?")
        case .continueLater, .intentionallyDeferred: String(localized: "Save to continue later?")
        case .abandoned: String(localized: "End without finishing?")
        case .stopped, .interrupted: String(localized: "End and keep the time?")
        }
    }

    private func modeLabel(_ mode: FocusMode) -> String {
        switch mode {
        case .countdown: String(localized: "Countdown")
        case .stopwatch: String(localized: "Stopwatch")
        case let .pomodoro(_, _, rounds): String(localized: "Pomodoro · \(rounds) rounds")
        case .openEnded: String(localized: "Open-ended focus")
        }
    }
}
