import Foundation

/// How much one day asks for, beside a goal of so many days a week or month:
/// the "20 minutes" of "3 a week, 20 minutes", with its small version.
///
/// It is stored only next to a weekly or monthly goal. App versions that do not
/// know it skip the key, read the same "3 a week" and count the same streak.
/// Saving the habit's edit form in such a version writes the config back
/// without this amount. That loss is accepted: the goal and every logged day
/// stay, and the amount can be set again here.
public struct HabitDayAmount: Codable, Equatable, Hashable, Sendable {
    /// An amount with its unit, a length of time, or a number of times a day.
    public var target: HabitTarget
    /// The least that still counts, of the same kind as `target`.
    public var small: HabitTarget?

    public init(target: HabitTarget, small: HabitTarget? = nil) {
        self.target = target
        self.small = small
    }

    /// Only amounts a single day can hold.
    public var isValid: Bool {
        switch target {
        case .binary, .avoidance: false
        case let .quota(_, period): period == .day && target.isValid
        case .quantitative, .timed: target.isValid
        }
    }
}

public struct HabitTargetConfig: Codable, Equatable, Hashable, Sendable {
    public var notes: String?
    public var targetCountPerDay: Int?
    /// What the habit asks for: a day's amount, or so many days a week or month.
    public var target: HabitTarget?
    /// What a day asks for when `target` counts days. See `HabitDayAmount`.
    public var perDay: HabitDayAmount?
    private var ownMinimum: HabitTarget?

    /// `minimumTarget` is the small version stored beside `target`; a day
    /// amount brings its own.
    public init(
        notes: String? = nil,
        targetCountPerDay: Int? = nil,
        target: HabitTarget? = nil,
        minimumTarget: HabitTarget? = nil,
        perDay: HabitDayAmount? = nil
    ) {
        self.notes = notes
        self.targetCountPerDay = targetCountPerDay
        self.target = target
        self.ownMinimum = minimumTarget
        self.perDay = perDay
    }

    private enum CodingKeys: String, CodingKey {
        case notes, targetCountPerDay, target, minimumTarget, perDay
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        targetCountPerDay = try values.decodeIfPresent(Int.self, forKey: .targetCountPerDay)
        target = try values.decodeIfPresent(HabitTarget.self, forKey: .target)
        ownMinimum = try values.decodeIfPresent(HabitTarget.self, forKey: .minimumTarget)
        perDay = try values.decodeIfPresent(HabitDayAmount.self, forKey: .perDay)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(notes, forKey: .notes)
        try values.encodeIfPresent(targetCountPerDay, forKey: .targetCountPerDay)
        try values.encodeIfPresent(target, forKey: .target)
        try values.encodeIfPresent(ownMinimum, forKey: .minimumTarget)
        try values.encodeIfPresent(perDay, forKey: .perDay)
    }
}

public extension HabitTargetConfig {
    /// What the habit asks for over its whole period: "3 a week" for a weekly
    /// goal, whatever its days hold.
    var ruleTarget: HabitTarget {
        if let target { return target }
        if let targetCountPerDay, targetCountPerDay > 1 {
            return .quota(count: targetCountPerDay, period: .day)
        }
        return .binary
    }

    /// What one day is logged against: the day's amount when a weekly or
    /// monthly goal has one, else the rule itself. Rings, rows, the board and
    /// the streak's days read this; `periodGoal` answers for the period.
    var effectiveTarget: HabitTarget { activePerDay?.target ?? ruleTarget }

    /// The small version of what a day is logged against.
    var minimumTarget: HabitTarget? {
        get {
            if let activePerDay { return activePerDay.small }
            return ownMinimum
        }
        set {
            if activePerDay != nil { perDay?.small = newValue } else { ownMinimum = newValue }
        }
    }

    /// The minimum stored beside `target` itself, which older rows and the
    /// stored columns hold. A day amount's small version is never part of it.
    var storedMinimum: HabitTarget? { ownMinimum }

    /// So many days a week or month. Nil when the habit counts single days.
    var periodGoal: (count: Int, period: HabitQuotaPeriod)? {
        guard case let .quota(count, period) = ruleTarget, period != .day else { return nil }
        return (count, period)
    }

    /// The day's amount and its small version, wherever they are stored. Nil
    /// when a day is simply done or not. Setting it leaves the period goal alone.
    var dayAmount: HabitDayAmount? {
        get {
            if periodGoal != nil { return perDay }
            let amount = HabitDayAmount(target: ruleTarget, small: ownMinimum)
            switch ruleTarget {
            case .binary, .avoidance: return nil
            case .quantitative, .timed, .quota: return amount
            }
        }
        set {
            if periodGoal != nil {
                perDay = newValue
                ownMinimum = nil
                return
            }
            perDay = nil
            targetCountPerDay = nil
            target = newValue?.target ?? (target == .avoidance ? .avoidance : .binary)
            ownMinimum = newValue?.small
        }
    }

    /// Asks for so many days a week or month, and keeps the day's amount.
    mutating func setPeriodGoal(count: Int, period: HabitQuotaPeriod) {
        let amount = dayAmount
        targetCountPerDay = nil
        target = .quota(count: max(1, count), period: period)
        dayAmount = amount
    }

    /// Goes back to counting single days, and keeps the day's amount.
    mutating func clearPeriodGoal() {
        guard periodGoal != nil else { return }
        let amount = perDay
        target = .binary
        dayAmount = amount
    }

    private var activePerDay: HabitDayAmount? { periodGoal == nil ? nil : perDay }
}

public enum HabitTargetValidator {
    public static func validate(_ config: HabitTargetConfig) -> HabitTargetValidationError? {
        let target = config.effectiveTarget
        guard config.ruleTarget.isValid, config.dayAmount?.isValid ?? true, target.isValid else { return .invalidTarget }
        guard let minimum = config.minimumTarget else { return nil }
        guard minimum.isValid else { return .invalidTarget }

        switch (target, minimum) {
        case (.binary, .binary), (.avoidance, .avoidance):
            return nil
        case let (.quantitative(targetValue, targetUnit), .quantitative(minimumValue, minimumUnit)):
            guard targetUnit.caseInsensitiveCompare(minimumUnit) == .orderedSame else {
                return .incompatibleMinimum
            }
            return minimumValue <= targetValue ? nil : .minimumExceedsTarget
        case let (.quota(targetCount, targetPeriod), .quota(minimumCount, minimumPeriod)):
            guard targetPeriod == minimumPeriod else { return .incompatibleMinimum }
            return minimumCount <= targetCount ? nil : .minimumExceedsTarget
        case let (.timed(targetSeconds), .timed(minimumSeconds)):
            return minimumSeconds <= targetSeconds ? nil : .minimumExceedsTarget
        default:
            return .incompatibleMinimum
        }
    }
}
