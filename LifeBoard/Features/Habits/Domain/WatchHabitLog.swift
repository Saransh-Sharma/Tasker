import Foundation
import LifeBoardContracts

extension BehaviorOccurrenceActionCommand {
    /// Whether a log made on the Watch still changes anything here.
    ///
    /// A Watch out of reach delivers its taps late, sometimes the next day. The
    /// habit was done when it was tapped, so a late log is kept; only one this
    /// phone already shows as settled is not worth applying.
    func isWorthApplying(given occurrences: [BehaviorOccurrenceSurfaceSnapshot]) -> Bool {
        occurrences.contains {
            $0.occurrenceID == occurrenceID && $0.behaviorID == behaviorID
                && ($0.result == .completed || $0.result == .skipped)
        } == false
    }
}
