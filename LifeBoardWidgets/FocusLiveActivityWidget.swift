import ActivityKit
import SwiftUI
import WidgetKit

/// The widget's colours, resolved from the design tokens rather than
/// re-transcribed.
///
/// Every value below used to be a `Color(red:green:blue:)` literal, and each was
/// a hand-copied approximation of a token that already existed — off by a single
/// 8-bit unit in each channel, which is exactly what transcription drift looks
/// like. A Live Activity sits on the Lock Screen next to nothing else the app
/// draws, so nobody ever noticed the app and its activity were a shade apart.
///
/// The `foundation*` statics are used rather than `Color.lifeboard(_:)` because
/// a widget extension has no `ThemeStore`.
private enum WidgetPalette {
    /// Was a red/green/blue literal resolving to `#FFF7D9`, against the
    /// canvas token's `#FFF7D8`.
    static let canvas = Color(SemanticColorTokens.foundationCanvas)
    /// Was a red/green/blue literal resolving to `#2B2117`, against
    /// `inkPrimary`'s `#2B2118`.
    static let ink = Color(SemanticColorTokens.inkPrimary)
    /// Was a red/green/blue literal resolving to `#F0CC87`, against the
    /// sun accent's `#F0CD87`.
    static let sun = Color(SemanticColorTokens.foundationSunAccent)
    /// Was a red/green/blue literal resolving to `#593D1F`, one unit from
    /// the focus-ring token — but it is used as body ink on the warm canvas, not
    /// as a focus ring, so it resolves to the ink role it was always playing.
    /// That also darkens it, which raises contrast on the cream background.
    static let bodyInk = Color(SemanticColorTokens.inkPrimary)
    /// The one value with no counterpart in the palette: a soft sage used as a
    /// completion mark's ground. Left as a literal deliberately rather than
    /// bent onto `statusSuccess` (`#5D6A4D`), which is far darker and would
    /// invert the mark's contrast.
    static let completionGround = Color(red: 0.77, green: 0.85, blue: 0.68)
}

struct FocusLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: context.state.phase == "paused" ? "pause.circle.fill" : "scope")
                    .font(.title2)
                    .foregroundStyle(WidgetPalette.bodyInk)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title)
                        .font(.headline)
                        .lineLimit(1)
                    focusTime(context.shown)
                    if let start = context.shown.progressStart, let end = context.shown.expectedEndAt, end > start {
                        ProgressView(timerInterval: start...end, countsDown: false) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                        .tint(WidgetPalette.bodyInk)
                    }
                }
                Spacer(minLength: 8)
                if context.shown.phase == "ended" {
                    Image(systemName: "checkmark")
                        .frame(width: 44, height: 44)
                        // Fixed dark ink on the fixed pale ground: the default foreground
                        // turns white in dark and in the Dynamic Island (~1.5:1).
                        .foregroundStyle(Color(SemanticColorTokens.foundationOnCelestialAccent))
                        .background(WidgetPalette.completionGround, in: Circle())
                        .accessibilityLabel("Focus done")
                } else if context.shown.phase != "stillFocusing" {
                    FocusActivityControls(context: context)
                }
            }
            .padding(16)
            .activityBackgroundTint(WidgetPalette.canvas)
            .activitySystemActionForegroundColor(WidgetPalette.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if context.shown.targetDuration == nil {
                        focusCompactMark(context.shown).frame(width: 44, height: 44)
                    } else {
                        FocusProgressRing(state: context.shown, diameter: 44)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.shown.phase != "ended", context.shown.phase != "stillFocusing" {
                        FocusActivityControls(context: context)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.attributes.title).font(.caption).lineLimit(1)
                        Spacer(minLength: 8)
                        focusTime(context.shown)
                    }
                }
            } compactLeading: {
                focusCompactMark(context.shown)
            } compactTrailing: {
                // The ring alone said "something is running" but not how long
                // is left; the time is what a glance at the island is for.
                focusCompactTime(context.shown)
            } minimal: {
                focusCompactMark(context.shown)
            }
            .keylineTint(WidgetPalette.sun)
        }
    }

    @ViewBuilder
    private func focusTime(_ state: FocusActivityAttributes.ContentState) -> some View {
        Group {
            if state.phase == "ended" {
                Text("Done · \(state.focusedText)")
            } else if state.phase == "stillFocusing" {
                Text("Still focusing · open LifeBoard")
                    .lineLimit(1)
            } else if state.phase == "paused" {
                Text("Paused \(durationLabel(state.pausedClock))")
                    .foregroundStyle(.secondary)
            } else if let end = state.expectedEndAt {
                // One text: a timer beside another text claims the whole row.
                Text("\(Text(timerInterval: Date()...max(Date().addingTimeInterval(1), end), countsDown: true)) · ends \(end.formatted(date: .omitted, time: .shortened))")
                    .lineLimit(1)
            } else {
                Text(state.countUpStart, style: .timer)
            }
        }
        .font(.subheadline.monospacedDigit())
    }

    @ViewBuilder
    private func focusCompactTime(_ state: FocusActivityAttributes.ContentState) -> some View {
        Group {
            if state.phase == "ended" {
                Text(state.focusedText)
            } else if state.phase == "paused" {
                Text(durationLabel(state.pausedClock))
            } else if let end = state.expectedEndAt {
                Text(timerInterval: Date()...max(Date().addingTimeInterval(1), end), countsDown: true)
            } else {
                Text(state.countUpStart, style: .timer)
            }
        }
        .font(.caption2.monospacedDigit())
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .frame(maxWidth: 52, alignment: .trailing)
    }

    /// Check when done, a dot when there is no end to fill towards, else the ring.
    @ViewBuilder
    private func focusCompactMark(_ state: FocusActivityAttributes.ContentState) -> some View {
        if state.phase == "ended" {
            Image(systemName: "checkmark")
                .foregroundStyle(WidgetPalette.sun)
                .accessibilityLabel("Focus done")
        } else if state.targetDuration == nil {
            Circle()
                .fill(WidgetPalette.sun)
                .frame(width: 8, height: 8)
                .accessibilityLabel("Focus session")
        } else {
            FocusProgressRing(state: state, diameter: 18)
        }
    }

    private func durationLabel(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded()))
        return seconds >= 3_600
            ? String(format: "%d:%02d:%02d", seconds / 3_600, seconds % 3_600 / 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

private extension ActivityViewContext where Attributes == FocusActivityAttributes {
    /// What to draw. The app may not run at the planned end, so the system
    /// marks the activity stale then and the widget shows it as done. An
    /// untimed session goes stale when the system stops the activity, eight
    /// hours in, and is still going.
    var shown: FocusActivityAttributes.ContentState {
        guard isStale, state.phase == "running" else { return state }
        var done = state
        guard let target = state.targetDuration else {
            done.phase = "stillFocusing"
            return done
        }
        done.phase = "ended"
        done.focusedDuration = target
        done.expectedEndAt = nil
        return done
    }
}

private extension FocusActivityAttributes.ContentState {
    /// "30 min"
    var focusedText: String {
        let minutes = Int(((focusedDuration ?? 0) / 60).rounded())
        return minutes < 60
            ? String(localized: "\(minutes) min")
            : String(localized: "\(minutes / 60) hr \(minutes % 60) min")
    }

    /// Time left, or time spent when the session has no end.
    var pausedClock: TimeInterval { targetDuration == nil ? (focusedDuration ?? 0) : remainingDuration }

    /// When an untimed session would have begun had it never paused.
    var countUpStart: Date { updatedAt.addingTimeInterval(-(focusedDuration ?? 0)) }
}

/// Pause or resume, acting in place through an intent instead of
/// opening the app, so a glance at the Lock Screen is enough.
private struct FocusActivityControls: View {
    let context: ActivityViewContext<FocusActivityAttributes>

    private var isPaused: Bool { context.state.phase == "paused" }

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: FocusLiveActivityCommandIntent(
                sessionID: context.attributes.sessionID,
                command: isPaused ? "resume" : "pause",
                token: context.state.primaryCommandToken
            )) {
                Image(systemName: isPaused ? "play.fill" : "pause.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    // Fixed dark ink on the fixed pale ground: the default foreground
                    // turns white in dark and in the Dynamic Island (~1.5:1).
                    .foregroundStyle(Color(SemanticColorTokens.foundationOnCelestialAccent))
                    .background(WidgetPalette.sun, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPaused ? "Resume focus" : "Pause focus")
        }
    }
}

/// How much of the session is done. Driven by the system timer while running,
/// so it advances with no updates from the app; frozen and honest while paused.
private struct FocusProgressRing: View {
    let state: FocusActivityAttributes.ContentState
    let diameter: CGFloat

    var body: some View {
        Group {
            if state.phase == "running", let start = state.progressStart, let end = state.expectedEndAt, end > start {
                ProgressView(timerInterval: start...end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.circular)
            } else {
                let target = state.targetDuration ?? 0
                let done = state.phase == "ended" ? 1 : (target > 0 ? max(0, min(1, 1 - state.remainingDuration / target)) : 0)
                ProgressView(value: done)
                    .progressViewStyle(.circular)
            }
        }
        .tint(WidgetPalette.sun)
        .frame(width: diameter, height: diameter)
    }
}

struct FastingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FastingActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "timer")
                    .font(.title2)
                    .foregroundStyle(WidgetPalette.bodyInk)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title)
                        .font(.headline)
                        .lineLimit(1)
                    fastingTime(context.state)
                }
                Spacer(minLength: 8)
                if context.state.phase == "active" {
                    // Finish runs in place through an intent and keeps the
                    // fast's record. There is no Cancel here: cancelling
                    // discards the fast, and one stray tap on the Lock Screen
                    // should never lose it. Cancel stays in the app.
                    Button(intent: FastingLiveActivityCommandIntent(
                        sessionID: context.attributes.sessionID,
                        command: "finish",
                        token: context.state.finishCommandToken
                    )) {
                        Image(systemName: "checkmark")
                            .frame(width: 44, height: 44)
                            // Fixed dark ink on the fixed pale ground: the default foreground
                            // turns white in dark and in the Dynamic Island (~1.5:1).
                            .foregroundStyle(Color(SemanticColorTokens.foundationOnCelestialAccent))
                            .background(WidgetPalette.completionGround, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("End fast")
                }
            }
            .padding(16)
            .activityBackgroundTint(WidgetPalette.canvas)
            .activitySystemActionForegroundColor(WidgetPalette.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "timer") }
                DynamicIslandExpandedRegion(.trailing) {
                    fastingElapsed(context.state)
                        .font(.subheadline.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.attributes.title).font(.caption).lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: "timer")
            } compactTrailing: {
                fastingElapsed(context.state)
                    .font(.caption2.monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 52, alignment: .trailing)
            } minimal: {
                Image(systemName: "timer")
            }
            .keylineTint(WidgetPalette.completionGround)
        }
    }

    /// Time fasted so far, counting up. A countdown to the target stopped at
    /// 0:00 once the target passed while the fast itself carried on, so the
    /// Lock Screen claimed nothing was happening; elapsed time never stops,
    /// and the goal is shown beside it as a time of day.
    @ViewBuilder
    private func fastingTime(_ state: FastingActivityAttributes.ContentState) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            fastingElapsed(state)
                .font(.subheadline.monospacedDigit())
            if state.phase == "active", let targetEndAt = state.targetEndAt {
                Text("Goal \(targetEndAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func fastingElapsed(_ state: FastingActivityAttributes.ContentState) -> some View {
        if state.phase == "active" {
            Text(state.startedAt, style: .timer)
        } else {
            Text(durationLabel(state.elapsedDuration))
                .foregroundStyle(.secondary)
        }
    }

    /// Fasts run for hours, so a finished one reads "16:05" (hours:minutes),
    /// not "965:12" in minutes:seconds.
    private func durationLabel(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int((interval / 60).rounded()))
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }
}

struct RoutineLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RoutineActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "repeat.circle.fill")
                    .font(.title2)
                    .foregroundStyle(WidgetPalette.bodyInk)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title).font(.headline).lineLimit(1)
                    Text(context.state.stepTitle).font(.caption).lineLimit(1)
                    routineProgress(context)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if context.state.status == "running"
                    || context.state.status == "paused"
                    || context.state.status == "interrupted" {
                    // Both act in place through intents, like Focus's controls,
                    // rather than opening the app and hoping it is ready.
                    Button(intent: primaryIntent(context)) {
                        Image(systemName: context.state.status == "running" ? "pause.fill" : "play.fill")
                            .frame(width: 44, height: 44)
                            // Fixed dark ink on the fixed pale ground: the default foreground
                            // turns white in dark and in the Dynamic Island (~1.5:1).
                            .foregroundStyle(Color(SemanticColorTokens.foundationOnCelestialAccent))
                            .background(WidgetPalette.sun, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(context.state.status == "running" ? "Pause routine" : "Resume routine")
                    Button(intent: RoutineLiveActivityCommandIntent(
                        runID: context.attributes.runID,
                        command: "stop",
                        token: context.state.stopCommandToken
                    )) {
                        Image(systemName: "stop.fill").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop routine")
                }
            }
            .padding(16)
            .activityBackgroundTint(WidgetPalette.canvas)
            .activitySystemActionForegroundColor(WidgetPalette.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "repeat.circle.fill")
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(context.state.completedStepCount)/\(context.state.totalStepCount)")
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.stepTitle).font(.caption).lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: "repeat")
            } compactTrailing: {
                Text("\(context.state.completedStepCount)/\(context.state.totalStepCount)")
                    .font(.caption2.monospacedDigit())
            } minimal: {
                Image(systemName: "repeat")
            }
            .keylineTint(WidgetPalette.sun)
        }
    }

    /// "1 of 3 · Ends 7:42". The end is left out once the step's timer runs out.
    private func routineProgress(_ context: ActivityViewContext<RoutineActivityAttributes>) -> Text {
        let place = "\(context.state.completedStepCount) of \(context.state.totalStepCount)"
        guard let endsAt = context.state.endsAt, context.isStale == false else { return Text(place) }
        return Text("\(place) · Ends \(endsAt.formatted(date: .omitted, time: .shortened))")
    }

    private func primaryIntent(
        _ context: ActivityViewContext<RoutineActivityAttributes>
    ) -> RoutineLiveActivityCommandIntent {
        RoutineLiveActivityCommandIntent(
            runID: context.attributes.runID,
            command: context.state.status == "running" ? "pause" : "resume",
            token: context.state.primaryCommandToken
        )
    }
}
