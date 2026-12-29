import Foundation

/// Which version of a habit its row leads with. In the easing-back days after
/// time away that is the small one, until it is logged.
enum HabitLeadVersion: Equatable, Sendable {
    case full
    case small

    static func leading(small: Double?, logged: Double, isEasingBack: Bool) -> HabitLeadVersion {
        guard isEasingBack, let small, logged < small else { return .full }
        return .small
    }
}

extension HabitRingModel {
    func leadVersion(isEasingBack: Bool = EasingBack.current() != nil) -> HabitLeadVersion {
        .leading(small: smallAmount, logged: amount, isEasingBack: isEasingBack)
    }

    /// "0 of 10 min" where the whole habit is 20: the amount against the
    /// version that leads. The ring itself always fills to the whole.
    func leadReading(isEasingBack: Bool = EasingBack.current() != nil) -> HomeHabitCopy.Amount? {
        guard let reading else { return nil }
        guard leadVersion(isEasingBack: isEasingBack) == .small, let smallAmount else { return reading }
        return .init(value: reading.value, target: smallAmount, unit: reading.unit, isTimed: reading.isTimed)
    }
}
