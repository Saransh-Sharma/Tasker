import SwiftUI

/// Every ring gesture as a named VoiceOver action.
struct HabitRingActions: ViewModifier {
    let reading: HabitRingGesture.Reading
    let logs: Bool
    let onOpen: (() -> Void)?
    let commit: (HabitAmountChange) -> Void

    private var isComplete: Bool { reading.saved >= reading.target }

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if logs {
                if isComplete == false {
                    Button("Log") { run(.tap) }
                }
                if isComplete == false, reading.isCheckIn == false {
                    Button("Finish") { run(.hold(fill: 1)) }
                }
                if let notch = HabitRingGesture.notch(on: reading) {
                    Button("Log small") { run(.hold(fill: notch)) }
                }
                if reading.saved > 0 {
                    Button("Undo log") { commit(reading.isCheckIn ? .set(0) : .add(-reading.step)) }
                }
            }
            if let onOpen {
                Button("Open", action: onOpen)
            }
        }
    }

    private func run(_ touch: HabitRingGesture.Touch) {
        if let change = HabitRingGesture.result(touch, on: reading).change { commit(change) }
    }
}

/// VoiceOver's swipe up and down, for amounts only: a check-in has no steps.
struct HabitRingAdjustment: ViewModifier {
    let isEnabled: Bool
    /// True for up.
    let step: (Bool) -> Void

    func body(content: Content) -> some View {
        if isEnabled {
            content.accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(true)
                case .decrement: step(false)
                @unknown default: break
                }
            }
        } else {
            content
        }
    }
}

/// Keyboard and pointer: Return is a tap; ⌥Return finishes, as a hold no mouse
/// or keyboard can make would; ↑/↓ step an amount by one.
struct HabitRingKeyboard: ViewModifier {
    let isEnabled: Bool
    let logs: Bool
    let tap: () -> Void
    let finish: () -> Void
    /// Nil for a check-in, which has no steps.
    let step: ((Bool) -> Void)?

    func body(content: Content) -> some View {
        content
            .focusable(isEnabled)
            .onKeyPress(.return, phases: .down) { press in
                if press.modifiers.contains(.option), logs { finish() } else { tap() }
                return .handled
            }
            .onKeyPress(.upArrow) { run(up: true) }
            .onKeyPress(.downArrow) { run(up: false) }
    }

    private func run(up: Bool) -> KeyPress.Result {
        guard logs, let step else { return .ignored }
        step(up)
        return .handled
    }
}

/// Tap and hold on the ring, in the form its container allows.
///
/// In a row that scrolls (Home's cards, Track's list) the ring only watches for
/// a press, which gives the touch back to the scroll view when the finger
/// travels: the `LongPressGesture` sequenced into a zero-distance `DragGesture`
/// claimed every touch from touch-down, so a swipe that began on a ring never
/// scrolled the row. The row gives up scrubbing for that; "Enter amount…" sets
/// any value.
///
/// Everywhere else the ring keeps the sequenced gesture, so a hold can slide
/// into a scrub. A UIKit long press was tried first and lost its release on
/// the Habit Board, so a hold never finished there.
struct HabitRingHoldGesture: ViewModifier {
    let isPressOnly: Bool
    let isEnabled: Bool
    /// Given the moment the finger went down, not the moment it was noticed.
    let began: (Date) -> Void
    let changed: (CGPoint, CGPoint) -> Void
    /// True when the finger lifted, false when the touch was taken away.
    let ended: (Bool) -> Void
    let tap: () -> Void

    @State private var pressTask: Task<Void, Never>?
    @State private var touchDown: Date?
    @GestureState private var isTouching = false

    func body(content: Content) -> some View {
        if isPressOnly {
            content
                .onTapGesture(perform: tap)
                // Never completes by itself: a long press with a finite
                // duration reports its end when it is recognised, not when the
                // finger lifts, and the lift is what logs the small version.
                .onLongPressGesture(
                    minimumDuration: .infinity,
                    maximumDistance: 12,
                    perform: {},
                    onPressingChanged: { pressing in
                        pressTask?.cancel()
                        pressTask = nil
                        guard pressing else {
                            finishPress()
                            return
                        }
                        guard isEnabled else { return }
                        let start = Date()
                        touchDown = start
                        pressTask = Task { @MainActor in
                            try? await Task.sleep(for: .seconds(HabitRingGeometry.holdDelay))
                            if Task.isCancelled == false { began(start) }
                        }
                    }
                )
                .onDisappear { pressTask?.cancel() }
        } else {
            // Tap and hold live on the same view. As a child gesture the hold
            // used to outrank the tap, so a quick tap never added a step;
            // recognizing them together, the ring keeps the hold's release
            // from counting as a tap.
            content
                .onTapGesture(perform: tap)
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: HabitRingGeometry.holdDelay, maximumDistance: 12)
                        .sequenced(before: DragGesture(minimumDistance: 0))
                        .updating($isTouching) { _, touching, _ in touching = true }
                        .onChanged { phase in
                            let start = touchDown ?? Date()
                            touchDown = start
                            guard isEnabled, case .second(true, let drag) = phase else { return }
                            // Without a report of the touch itself, the hold
                            // was recognised this long after it.
                            began(min(start, Date().addingTimeInterval(-HabitRingGeometry.holdDelay)))
                            if let drag { changed(drag.startLocation, drag.location) }
                        }
                        .onEnded { _ in ended(true) },
                    including: isEnabled ? .all : .subviews
                )
                // `onEnded` stays silent when a scroll takes the touch away;
                // the gesture state still resets.
                .onChange(of: isTouching) { _, touching in
                    guard touching == false else { return }
                    touchDown = nil
                    ended(false)
                }
        }
    }

    /// A busy main thread can deliver the lift before the hold was noticed.
    /// It was still a hold.
    private func finishPress() {
        if let touchDown, Date().timeIntervalSince(touchDown) >= HabitRingGeometry.holdDelay { began(touchDown) }
        touchDown = nil
        ended(true)
    }
}
