import Foundation
import LifeBoardDomain

/// What a touch on a habit's ring does, on every surface.
///
/// - Tap: done for a yes/no habit, one step for an amount. A done yes/no habit
///   taps back to not done.
/// - Hold: finish. The fill rises to a notch at the small version; letting go
///   there logs small, holding on logs the whole target, and letting go before
///   the notch logs nothing.
enum HabitRingGesture {
    struct Reading: Equatable {
        let saved: Double
        let target: Double
        let step: Double
        /// The small version's amount, when the habit has one.
        var small: Double?
        var isCheckIn = false
    }

    enum Touch: Equatable {
        case tap
        /// Let go, or still holding at 1, with the ring filled this far from
        /// what is saved to the target.
        case hold(fill: Double)
    }

    enum Result: Equatable {
        case done(HabitAmountChange)
        case notDone(HabitAmountChange)
        case step(HabitAmountChange)
        case small(HabitAmountChange)
        case nothing

        var change: HabitAmountChange? {
            switch self {
            case .done(let change), .notDone(let change), .step(let change), .small(let change): change
            case .nothing: nil
            }
        }
    }

    static func result(_ touch: Touch, on reading: Reading) -> Result {
        let isComplete = reading.saved >= reading.target
        switch touch {
        case .tap:
            guard reading.isCheckIn else { return .step(.add(reading.step)) }
            return isComplete ? .notDone(.set(0)) : .done(.set(reading.target))
        case .hold(let fill):
            guard isComplete == false else { return .nothing }
            if fill >= 1 { return .done(.set(reading.target)) }
            if let small = reading.small, let notch = notch(on: reading), fill >= notch { return .small(.set(small)) }
            return .nothing
        }
    }

    /// How far the fill has to rise to reach the small version. Nil once the
    /// small version is behind, or when there is none.
    static func notch(on reading: Reading) -> Double? {
        guard let small = reading.small, small > reading.saved, small < reading.target else { return nil }
        return (small - reading.saved) / (reading.target - reading.saved)
    }

    /// The fill at this share of the hold's time. The notch is reached by half
    /// time at the latest: at "8 of 10" an even fill would leave a tenth of a
    /// second to let go in.
    static func fill(at time: Double, notch: Double?) -> Double {
        let time = min(max(time, 0), 1)
        guard let notch, notch > 0.5 else { return time }
        return time < 0.5 ? time / 0.5 * notch : notch + (time - 0.5) / 0.5 * (1 - notch)
    }
}
