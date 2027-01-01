import SwiftUI
import UIKit

// MARK: - Geometry and rules

/// Everything about the habit ring that can be decided without drawing: what a
/// tap adds, how a hold fills, where a finger on the ring lands, and what
/// VoiceOver says. Pure, so the feel of the control is pinned by tests.
enum HabitRingGeometry {
    /// A press becomes a hold after this long without release.
    static let holdDelay: TimeInterval = 0.25
    /// A hold fills from the logged amount to the target over this long.
    static let holdFillDuration: TimeInterval = 0.6
    /// Scrubbing may overshoot the target to show extra effort, to this much.
    static let overachievementCeiling: Double = 1.5
    /// More detents than this and each one stops being felt; haptics thin out.
    static let maximumHapticDetents = 8

    static func fraction(value: Double, target: Double) -> Double {
        guard target > 0, value.isFinite else { return 0 }
        return min(max(0, value / target), overachievementCeiling)
    }

    /// Fill progress for a press held this long; nil while it is still a tap.
    static func holdProgress(elapsed: TimeInterval) -> Double? {
        guard elapsed >= holdDelay else { return nil }
        return min(1, (elapsed - holdDelay) / holdFillDuration)
    }

    /// The amount shown while a hold fills: from what is logged toward the
    /// target. A hold never lowers an amount already past the target.
    static func holdValue(progress: Double, saved: Double, target: Double) -> Double {
        guard saved < target else { return saved }
        return saved + (target - saved) * min(max(progress, 0), 1)
    }

    /// Which amount a finger at `point` means, continuing from `previous` so a
    /// drag past twelve o'clock carries on into the second lap instead of
    /// jumping back to zero. Snaps to `step`.
    static func scrubValue(
        at point: CGPoint,
        center: CGPoint,
        previous: Double,
        target: Double,
        step: Double
    ) -> Double {
        guard target > 0 else { return previous }
        let dx = Double(point.x - center.x)
        let dy = Double(point.y - center.y)
        // Clockwise from twelve o'clock, in turns 0..<1.
        var turns = atan2(dx, -dy) / (2 * .pi)
        if turns < 0 { turns += 1 }
        let previousFraction = previous / target
        let candidates = [turns, turns + 1].filter { $0 <= overachievementCeiling + 0.25 }
        let nearest = candidates.min { abs($0 - previousFraction) < abs($1 - previousFraction) } ?? turns
        let clamped = min(max(0, nearest), overachievementCeiling)
        return snap(clamped * target, step: step, target: target)
    }

    static func snap(_ value: Double, step: Double, target: Double) -> Double {
        guard step > 0 else { return value }
        let snapped = (value / step).rounded() * step
        return min(max(0, snapped), target * overachievementCeiling)
    }

    /// How many step boundaries a change crossed — one detent haptic each,
    /// thinned so large targets do not buzz continuously.
    static func detentsCrossed(from: Double, to: Double, step: Double, target: Double) -> Int {
        guard step > 0 else { return 0 }
        let crossed = abs(Int((to / step).rounded(.down)) - Int((from / step).rounded(.down)))
        let totalSteps = max(1, Int((target / step).rounded(.up)))
        guard totalSteps > maximumHapticDetents else { return crossed }
        let detentSize = Double(totalSteps) / Double(maximumHapticDetents)
        return Int((Double(crossed) / detentSize).rounded(.down))
    }

    /// Whether a touch began on the ring's stroke rather than its middle.
    static func isOnStroke(_ point: CGPoint, center: CGPoint, radius: CGFloat, tolerance: CGFloat = 16) -> Bool {
        let distance = hypot(point.x - center.x, point.y - center.y)
        return abs(distance - radius) <= tolerance
    }

    /// Step boundaries worth drawing as ticks on the track (small targets only).
    static func tickFractions(target: Double, step: Double) -> [Double] {
        guard step > 0, target > 0 else { return [] }
        let count = Int((target / step).rounded(.up))
        guard count > 1, count <= 12 else { return [] }
        return (1..<count).map { Double($0) * step / target }
    }

    static func centerText(value: Double, target: Double, isTimed: Bool) -> String {
        if isTimed {
            return "\(Int((value / 60).rounded(.down)))/\(Int((target / 60).rounded()))"
        }
        return "\(formatted(value))/\(formatted(target))"
    }

    static func accessibilityValue(value: Double, target: Double, unit: String, isTimed: Bool) -> String {
        if isTimed {
            return "\(Int((value / 60).rounded(.down))) of \(Int((target / 60).rounded())) minutes"
        }
        let trimmedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedUnit.isEmpty
            ? "\(formatted(value)) of \(formatted(target))"
            : "\(formatted(value)) of \(formatted(target)) \(trimmedUnit)"
    }

    static func formatted(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }
}

// MARK: - Control

/// Log a habit where it is shown. `HabitRingGesture` decides what a tap and a
/// hold do; hold and slide around the ring to set any amount.
///
/// The ring owns only the gesture and its motion. The caller owns the write
/// (`onChange`) and reports whether it persisted, so completion motion never
/// plays for a save that failed — `DESIGN.md`: effects after persistence.
struct HabitProgressRing: View {
    enum TapBehavior {
        /// `HabitRingGesture`'s rule: done, one step, or back to not done.
        case log
        /// For a ring that only shows state, such as a slips-only habit.
        case perform(() -> Void)

        var logs: Bool { if case .log = self { return true }; return false }
    }

    enum Size {
        case hero, board, card, row

        var diameter: CGFloat {
            switch self {
            case .hero: 120
            case .board: 56
            case .card: 48
            case .row: 36
            }
        }

        var lineWidth: CGFloat {
            switch self {
            case .hero: 10
            case .board: 6
            case .card: 5
            case .row: 4
            }
        }

        var supportsScrub: Bool { self != .row }
    }

    let title: String
    let value: Double
    let target: Double
    let step: Double
    let unit: String
    let isTimed: Bool
    var habitID: UUID? = nil
    var size: Size = .board
    var tapBehavior: TapBehavior = .log
    /// A yes/no habit: no steps, and a done ring taps back to not done.
    var isCheckIn = false
    /// The small version's amount: the hold's notch.
    var smallValue: Double? = nil
    /// Check-ins have no count worth printing in the middle of the ring.
    var showsCount = true
    /// The habit's own colour for the arc, the done disc and the bead. `nil`
    /// keeps the shared sage, so callers that do not know a habit's colour
    /// are unchanged.
    var tint: Color? = nil
    /// Ink for the tick on the done disc; light on deep tints.
    var completedMarkTint: Color? = nil
    /// A symbol in the middle of a count-less ring: the habit's icon.
    var centerSymbol: String? = nil
    /// `false` for a ring that only shows state (a lapse-only habit is clean
    /// by default and is never completed by holding).
    var holdEnabled = true
    /// `false` keeps a full ring as a ring: a quit habit's clean state is a
    /// protected arc around its icon, not a ticked-off task.
    var showsCompletionDisc = true
    /// Opens the habit, offered to VoiceOver beside the logging actions.
    var onOpen: (() -> Void)? = nil
    /// Persist a change; return true once it is saved.
    let onChange: (HabitAmountChange) async -> Bool

    @Environment(\.lifeBoardMotionContext) private var motion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @TapIsKeyboardDismissal private var tapIsKeyboardDismissal: Bool

    @State private var liveValue: Double?
    @State private var holdStartedAt: Date?
    @State private var holdTask: Task<Void, Never>?
    @State private var holdEndedAt = Date.distantPast
    @State private var isScrubbing = false
    @State private var isCommitting = false
    @State private var correction: HabitRingGesture.Reading?
    @State private var firstLight = false
    @State private var bloomTrigger = 0
    @State private var burstTrigger = 0
    @State private var completionProgress: Double = 0
    @State private var shakeOffset: CGFloat = 0

    private var arcTint: Color { tint ?? Color(SemanticColorTokens.foundationSageInk) }
    private var displayedValue: Double { liveValue ?? value }
    private var isComplete: Bool { displayedValue >= target }
    private var reading: HabitRingGesture.Reading {
        .init(saved: value, target: target, step: step, small: smallValue, isCheckIn: isCheckIn)
    }
    private var notchFraction: Double? {
        guard let smallValue, smallValue > 0, smallValue < target else { return nil }
        return smallValue / target
    }
    private var actions: HabitRingActions {
        HabitRingActions(reading: reading, logs: tapBehavior.logs, onOpen: onOpen, commit: { commit($0) })
    }
    private var spatialMotion: Bool { motion.allowsSpatialMotion && motion.comfortProfile != .calm }

    var body: some View {
        Group {
            // A check-in is one tap at any size; only an amount needs − and +.
            if dynamicTypeSize.isAccessibilitySize, isCheckIn == false, tapBehavior.logs {
                HabitRingStepper(
                    title: title,
                    value: displayedValue,
                    target: target,
                    unit: unit,
                    isTimed: isTimed,
                    canAdd: displayedValue < target,
                    onStep: { step(up: $0) },
                    actions: actions
                )
            } else {
                ring
            }
        }
        .alert(
            title,
            isPresented: Binding(get: { correction != nil }, set: { if !$0 { correction = nil } }),
            presenting: correction
        ) { pending in
            let adjusted = max(0, pending.saved - pending.step)
            let next = HabitRingGeometry.formatted(isTimed ? adjusted / 60 : adjusted)
            Button("Change to \(next)") {
                guard reading == pending else { return }
                step(up: false)
            }
            Button("Cancel", role: .cancel) {}
        } message: { pending in
            Text(HabitRingGeometry.accessibilityValue(
                value: pending.saved, target: pending.target, unit: unit, isTimed: isTimed
            ))
        }
        .onChange(of: habitID) { _, _ in correction = nil }
        .onChange(of: reading) { _, _ in correction = nil }
        .onAppear { completionProgress = value >= target ? 1 : 0 }
        .onReceive(NotificationCenter.default.publisher(for: .lifeboardFirstLightFired)) { notification in
            guard isCommitting, let habitID,
                  notification.userInfo?["habitID"] as? String == habitID.uuidString else { return }
            firstLight = true
        }
        .onDisappear {
            holdTask?.cancel()
            holdTask = nil
            holdStartedAt = nil
            isScrubbing = false
            liveValue = nil
        }
        .onChange(of: value) { _, newValue in
            // The store caught up with what the ring showed; stop overriding it.
            if let liveValue, abs(liveValue - newValue) < 0.0001 { self.liveValue = nil }
            if isCommitting == false { completionProgress = newValue >= target ? 1 : 0 }
        }
    }

    private var ring: some View {
        let center = CGPoint(x: size.diameter / 2, y: size.diameter / 2)
        let radius = (size.diameter - size.lineWidth) / 2
        return ZStack {
                HabitRingTrack(
                    fraction: HabitRingGeometry.fraction(value: displayedValue, target: target),
                    ticks: size == .row ? [] : HabitRingGeometry.tickFractions(target: target, step: step),
                    notchFraction: notchFraction,
                    ghostFraction: holdStartedAt != nil && isScrubbing == false && value < target ? 1 : nil,
                    lineWidth: size.lineWidth,
                    completionProgress: completionProgress,
                    tint: arcTint,
                    markTint: completedMarkTint ?? Color.lifeboard(.textInverse),
                    showsCompletionDisc: showsCompletionDisc
                )
                if isScrubbing {
                    HabitRingBead(
                        fraction: HabitRingGeometry.fraction(value: displayedValue, target: target),
                        radius: radius,
                        diameter: size.lineWidth + 6,
                        tint: arcTint
                    )
                }
                if showsCount == false, let centerSymbol {
                    Image(systemName: centerSymbol)
                        .lifeboardFont(size == .hero ? .title3 : .headline)
                        .foregroundStyle(arcTint)
                        .opacity(completionProgress >= 1 && showsCompletionDisc ? 0 : 1)
                        .accessibilityHidden(true)
                }
                if showsCount {
                    HabitRingCenter(
                        value: displayedValue,
                        target: target,
                        unit: unit,
                        isTimed: isTimed,
                        size: size,
                        isComplete: completionProgress >= 1
                    )
                }
        }
        .frame(width: size.diameter, height: size.diameter)
        .contentShape(Circle())
        .modifier(HabitRingHoldGesture(
            isPressOnly: size == .card || size.supportsScrub == false,
            isEnabled: holdEnabled,
            began: { touchDown in if holdStartedAt == nil { beginHold(from: touchDown) } },
            changed: { start, location in continueHoldGesture(from: start, to: location, center: center, radius: radius) },
            ended: { released in endHold(released: released) },
            tap: { tap() }
        ))
        .scaleEffect(holdStartedAt != nil && spatialMotion ? 0.97 : 1)
        .animation(MotionProfile.press.animation(reduceMotion: motion.effectiveReduceMotion), value: holdStartedAt != nil)
        .offset(x: shakeOffset)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .lifeboardClayPressBloom(trigger: bloomTrigger)
        .lifeboardCompletionBurst(trigger: burstTrigger)
        // No context menu on the ring itself: its long-press fired half-way
        // through a hold. Callers put secondary actions on the label instead.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(
            showsCount
                ? HabitRingGeometry.accessibilityValue(value: displayedValue, target: target, unit: unit, isTimed: isTimed)
                : (isComplete ? String(localized: "Done") : String(localized: "Not done"))
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { tap() }
        .modifier(HabitRingAdjustment(isEnabled: isCheckIn == false && tapBehavior.logs) { step(up: $0) })
        .modifier(actions)
        .modifier(HabitRingKeyboard(
            isEnabled: holdEnabled, logs: tapBehavior.logs, tap: { tap() },
            finish: { commit(.set(max(target, value))) }, step: isCheckIn ? nil : { step(up: $0) }
        ))
        .hoverEffect(.highlight)
    }

    // MARK: Gestures

    private func continueHoldGesture(from start: CGPoint, to location: CGPoint, center: CGPoint, radius: CGFloat) {
        guard size.supportsScrub, isCheckIn == false else { return }
        let moved = hypot(location.x - start.x, location.y - start.y)
        if isScrubbing == false, moved > 6,
           HabitRingGeometry.isOnStroke(start, center: center, radius: radius, tolerance: radius * 0.6) {
            beginScrub()
        }
        if isScrubbing { scrub(to: location, center: center) }
    }

    private func step(up: Bool) {
        if let change = HabitRingGesture.step(up: up, on: reading) { commit(change) }
    }

    private func tap() {
        // The release that ends a hold is not a tap, whichever of the two the
        // system reports first.
        guard holdStartedAt == nil, Date().timeIntervalSince(holdEndedAt) > 0.15 else { return }
        // `DESIGN.md`, keyboard contract: while typing, this tap only puts the
        // keyboard away. A tap meant to dismiss must not log a step; holds and
        // scrubs are deliberate and still commit.
        guard tapIsKeyboardDismissal == false else { return }
        switch tapBehavior {
        case .log:
            guard !isCommitting else { return }
            if !isCheckIn, value >= target {
                correction = reading
            } else if let change = HabitRingGesture.result(.tap, on: reading).change {
                commit(change)
            }
        case .perform(let action):
            Haptic.pick.play()
            action()
        }
    }

    private func beginHold(from touchDown: Date) {
        holdStartedAt = touchDown
        Haptic.pick.play()
        let reading = reading
        guard reading.saved < reading.target, isCommitting == false else { return }
        let notch = HabitRingGesture.notch(on: reading)
        holdTask?.cancel()
        holdTask = Task { @MainActor in
            var lastValue = reading.saved
            var lastFill = 0.0
            while Task.isCancelled == false {
                let fill = HabitRingGesture.fill(heldFor: Date().timeIntervalSince(touchDown), on: reading)
                let next = HabitRingGeometry.holdValue(progress: fill, saved: reading.saved, target: reading.target)
                if let notch, lastFill < notch, fill >= notch {
                    Haptic.threshold.play()
                } else if HabitRingGeometry.detentsCrossed(from: lastValue, to: next, step: reading.step, target: reading.target) > 0 {
                    Haptic.pick.play()
                }
                lastValue = next
                lastFill = fill
                liveValue = next
                if case .done(let change) = HabitRingGesture.result(.hold(fill: fill), on: reading) {
                    Haptic.threshold.play()
                    holdTask = nil
                    commit(change, fromHold: true)
                    return
                }
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    private func beginScrub() {
        holdTask?.cancel()
        holdTask = nil
        isScrubbing = true
        liveValue = value
    }

    private func scrub(to location: CGPoint, center: CGPoint) {
        let previous = liveValue ?? value
        let next = HabitRingGeometry.scrubValue(at: location, center: center, previous: previous, target: target, step: step)
        guard next != previous else { return }
        if HabitRingGeometry.detentsCrossed(from: previous, to: next, step: step, target: target) > 0 {
            Haptic.pick.play()
        }
        if (previous < target) != (next < target) || next >= target * HabitRingGeometry.overachievementCeiling {
            Haptic.threshold.play()
        }
        liveValue = next
    }

    /// `released` is false when the system took the touch away, for a scroll
    /// for example. Nothing is logged then.
    private func endHold(released: Bool) {
        guard let touchDown = holdStartedAt else { return }
        holdStartedAt = nil
        holdEndedAt = Date()
        if isScrubbing {
            isScrubbing = false
            if released, let liveValue, liveValue != value { commit(.set(liveValue)) } else { drain() }
            return
        }
        guard let holdTask else { return }
        holdTask.cancel()
        self.holdTask = nil
        let fill = HabitRingGesture.fill(heldFor: holdEndedAt.timeIntervalSince(touchDown), on: reading)
        if released, let change = HabitRingGesture.result(.hold(fill: fill), on: reading).change {
            commit(change, fromHold: true)
        } else {
            drain()
        }
    }

    /// Let go too soon: spring back to what is saved.
    private func drain() {
        withAnimation(InteractionMotion.dragRelease(reduceMotion: motion.effectiveReduceMotion)) {
            liveValue = nil
        }
    }

    // MARK: Commit

    private func commit(_ change: HabitAmountChange, fromHold: Bool = false) {
        guard isCommitting == false else { return }
        let before = value
        let optimistic = HabitAmountRule.apply(change, to: before, target: target)
        let wasComplete = before >= target
        let willComplete = optimistic >= target
        // The small version makes the day count, so reaching it is a commitment.
        let reachesSmall = smallValue.map { before < $0 && optimistic >= $0 } ?? false
        firstLight = false
        isCommitting = true
        Task { @MainActor in
            let saved = await onChange(change)
            isCommitting = false
            guard saved else {
                failed()
                return
            }
            // A scrub can preview its amount. A tap waits for the store.
            withAnimation(MotionProfile.localState.animation(reduceMotion: !spatialMotion)) {
                liveValue = nil
            }
            if willComplete, wasComplete == false {
                celebrate()
            } else if willComplete == false, wasComplete {
                Haptic.decline.play()
                withAnimation(InteractionMotion.completion(reduceMotion: motion.effectiveReduceMotion)) {
                    completionProgress = 0
                }
            } else if reachesSmall {
                Haptic.commit.play()
            } else if !fromHold, before != optimistic {
                if spatialMotion { bloomTrigger &+= 1 }
                Haptic.pick.play()
            }
        }
    }

    /// Ring closes, tick draws, burst behind — after the save, never before.
    private func celebrate() {
        Haptic.commit.play()
        if spatialMotion && !firstLight { burstTrigger &+= 1 }
        withAnimation(InteractionMotion.completion(reduceMotion: spatialMotion == false)) {
            completionProgress = 1
        }
    }

    private func failed() {
        Haptic.fail.play()
        withAnimation(InteractionMotion.dragRelease(reduceMotion: motion.effectiveReduceMotion)) {
            liveValue = nil
        }
        guard spatialMotion else { return }
        Task { @MainActor in
            for offset in [4.0, -4.0, 3.0, -3.0, 0.0] {
                withAnimation(MotionProfile.press.animation(reduceMotion: false)) { shakeOffset = offset }
                try? await Task.sleep(for: .milliseconds(48))
            }
        }
    }
}

// MARK: - Pieces

/// Track, progress arc, overachievement lap, step ticks, the hold's ghost
/// arc, and the completed disc with its tick.
private struct HabitRingTrack: View {
    let fraction: Double
    let ticks: [Double]
    let notchFraction: Double?
    let ghostFraction: Double?
    let lineWidth: CGFloat
    let completionProgress: Double
    var tint: Color = Color(SemanticColorTokens.foundationSageInk)
    var markTint: Color = Color.lifeboard(.textInverse)
    var showsCompletionDisc = true

    var body: some View {
        ZStack {
            // Inset so the stroke sits inside the frame: centred on the edge,
            // half of it was clipped flat by effects that rasterize to bounds,
            // which drew the ring as an octagon.
            Circle()
                .inset(by: lineWidth / 2)
                .stroke(Color(SemanticColorTokens.foundationSurfaceRecessed), lineWidth: lineWidth)
            // The recessed groove is close to the card's own colour, so the
            // line an open task's circle uses says where the ring is.
            Circle()
                .inset(by: lineWidth / 2)
                .stroke(Color(SemanticColorTokens.inkTertiary), lineWidth: max(1.5, lineWidth * 0.3))
            if let ghostFraction {
                Circle()
                    .inset(by: lineWidth / 2)
                    .trim(from: 0, to: ghostFraction)
                    .stroke(
                        tint.opacity(0.35),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: [2, lineWidth])
                    )
                    .rotationEffect(.degrees(-90))
                    .transition(.opacity)
            }
            Circle()
                .inset(by: lineWidth / 2)
                .trim(from: 0, to: min(1, fraction))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if fraction > 1 {
                // Past the target: a second, lighter lap rather than a full ring
                // that stops saying anything.
                Circle()
                    .inset(by: lineWidth / 2)
                    .trim(from: 0, to: fraction - 1)
                    .stroke(tint.opacity(0.45), style: StrokeStyle(lineWidth: lineWidth * 0.6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(lineWidth * 1.2)
            }
            ForEach(ticks, id: \.self) { tick in
                Circle()
                    .fill(Color(tick <= fraction ? SemanticColorTokens.foundationSurfaceSolid : SemanticColorTokens.inkTertiary).opacity(tick <= fraction ? 0.7 : 1))
                    .frame(width: lineWidth * (tick <= fraction ? 0.4 : 0.8), height: lineWidth * (tick <= fraction ? 0.4 : 0.8))
                    .offset(y: -1)
                    .modifier(RingTickPlacement(fraction: tick, lineWidth: lineWidth))
            }
            if let notchFraction {
                Capsule()
                    .fill(Color(SemanticColorTokens.inkPrimary))
                    .frame(width: 2, height: lineWidth)
                    .rotationEffect(.degrees(notchFraction * 360))
                    .modifier(RingTickPlacement(fraction: notchFraction, lineWidth: lineWidth))
            }
            if completionProgress > 0, showsCompletionDisc {
                Circle()
                    .fill(tint)
                    .padding(lineWidth / 2)
                    .opacity(completionProgress)
                CompletionMark(progress: completionProgress)
                    .stroke(markTint, style: StrokeStyle(lineWidth: max(2, lineWidth * 0.45), lineCap: .round, lineJoin: .round))
                    .padding(lineWidth * 2.2)
            }
        }
    }
}

private struct RingTickPlacement: ViewModifier {
    let fraction: Double
    let lineWidth: CGFloat

    func body(content: Content) -> some View {
        GeometryReader { proxy in
            let radius = (min(proxy.size.width, proxy.size.height) - lineWidth) / 2
            let angle = fraction * 2 * .pi
            content.position(
                x: proxy.size.width / 2 + radius * sin(angle),
                y: proxy.size.height / 2 - radius * cos(angle)
            )
        }
    }
}

private struct HabitRingBead: View {
    let fraction: Double
    let radius: CGFloat
    let diameter: CGFloat
    var tint: Color = Color(SemanticColorTokens.foundationSageInk)

    var body: some View {
        let angle = min(fraction, HabitRingGeometry.overachievementCeiling) * 2 * .pi
        Circle()
            .fill(Color(SemanticColorTokens.foundationSurfaceSolid))
            .overlay(Circle().stroke(tint, lineWidth: 2))
            .frame(width: diameter, height: diameter)
            .offset(x: radius * sin(angle), y: -radius * cos(angle))
            .transition(.scale.combined(with: .opacity))
            .allowsHitTesting(false)
    }
}

private struct HabitRingCenter: View {
    let value: Double
    let target: Double
    let unit: String
    let isTimed: Bool
    let size: HabitProgressRing.Size
    let isComplete: Bool

    var body: some View {
        switch size {
        case .hero:
            VStack(spacing: 4) {
                NumericRoll(value: isTimed ? (value / 60).rounded(.down) : value, unit: nil, emphasis: .standard)
                Text(isTimed ? "of \(Int((target / 60).rounded())) min" : "of \(HabitRingGeometry.formatted(target)) \(unit)")
                    .lifeboardFont(.caption2)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            .opacity(isComplete ? 0 : 1)
        case .board, .card:
            Text(HabitRingGeometry.centerText(value: value, target: target, isTimed: isTimed))
                .lifeboardFont(.caption2)
                .monospacedDigit()
                .contentTransition(.numericText(value: value))
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .opacity(isComplete ? 0 : 1)
        case .row:
            EmptyView()
        }
    }
}

/// At accessibility text sizes the ring gives way to buttons: the same
/// actions, laid out so they never overlap or shrink.
private struct HabitRingStepper: View {
    let title: String
    let value: Double
    let target: Double
    let unit: String
    let isTimed: Bool
    let canAdd: Bool
    /// True for up.
    let onStep: (Bool) -> Void
    let actions: HabitRingActions

    var body: some View {
        HStack(spacing: 12) {
            Button {
                onStep(false)
            } label: {
                Image(systemName: "minus").frame(width: 44, height: 44)
            }
            .disabled(value <= 0)
            .accessibilityLabel("Less \(title)")
            Text(HabitRingGeometry.accessibilityValue(value: value, target: target, unit: unit, isTimed: isTimed))
                .lifeboardFont(.body)
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .center)
                .modifier(actions)
            Button {
                onStep(true)
            } label: {
                Image(systemName: "plus").frame(width: 44, height: 44)
            }
            .disabled(canAdd == false)
            .accessibilityLabel("More \(title)")
        }
        .buttonStyle(.lifeBoardChip)
    }
}
