import SwiftUI
import UIKit

/// Press and hold, then drag, reporting vertical travel.
///
/// UIKit's long press rather than SwiftUI's `LongPressGesture` sequenced into a
/// `DragGesture`: that pair holds the touch from the moment the finger lands,
/// so a swipe that began on a block could not scroll the canvas. This one fails
/// as soon as the finger travels before the hold, and the scroll view gets it.
struct PlanBlockHoldGesture: UIGestureRecognizerRepresentable {
    let began: () -> Void
    let moved: (CGFloat) -> Void
    /// `nil` when the touch was interrupted rather than lifted.
    let ended: (CGFloat?) -> Void

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var startY: CGFloat = 0

        /// Beside the block's tap, but never beside a scroll: once the hold is
        /// recognized the canvas stays put under the drag.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            (other is UIPanGestureRecognizer) == false
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.28
        recognizer.allowableMovement = 10
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        // Window coordinates: the block itself moves under the finger.
        let y = recognizer.location(in: nil).y
        switch recognizer.state {
        case .began:
            context.coordinator.startY = y
            began()
        case .changed:
            moved(y - context.coordinator.startY)
        case .ended:
            ended(y - context.coordinator.startY)
        case .cancelled, .failed:
            ended(nil)
        default:
            break
        }
    }
}
