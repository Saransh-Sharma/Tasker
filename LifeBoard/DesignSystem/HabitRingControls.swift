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
                if isComplete == false || reading.isCheckIn == false {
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
    let step: (Int) -> Void

    func body(content: Content) -> some View {
        if isEnabled {
            content.accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(1)
                case .decrement: step(-1)
                @unknown default: break
                }
            }
        } else {
            content
        }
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
    let began: () -> Void
    let changed: (CGPoint, CGPoint) -> Void
    /// True when the finger lifted, false when the touch was taken away.
    let ended: (Bool) -> Void
    let tap: () -> Void

    @State private var pressTask: Task<Void, Never>?
    @GestureState private var isHolding = false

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
                            ended(true)
                            return
                        }
                        guard isEnabled else { return }
                        pressTask = Task { @MainActor in
                            try? await Task.sleep(for: .seconds(HabitRingGeometry.holdDelay))
                            if Task.isCancelled == false { began() }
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
                        .updating($isHolding) { phase, holding, _ in
                            if case .second(true, _) = phase { holding = true }
                        }
                        .onChanged { phase in
                            guard isEnabled, case .second(true, let drag) = phase else { return }
                            began()
                            if let drag { changed(drag.startLocation, drag.location) }
                        }
                        .onEnded { _ in ended(true) },
                    including: isEnabled ? .all : .subviews
                )
                // `onEnded` stays silent when a scroll takes the touch away;
                // the gesture state still resets.
                .onChange(of: isHolding) { _, holding in
                    if holding == false { ended(false) }
                }
        }
    }
}
