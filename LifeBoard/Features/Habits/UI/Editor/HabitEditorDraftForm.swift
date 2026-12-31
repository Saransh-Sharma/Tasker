import Foundation
import LifeBoardDomain

/// The five answers to "How often".
enum HabitFrequencyChoice: String, CaseIterable, Sendable {
    case everyDay, someDays, aWeek, aMonth, everyFewDays

    var title: String {
        switch self {
        case .everyDay: String(localized: "Every day")
        case .someDays: String(localized: "Some days")
        case .aWeek: String(localized: "A week")
        case .aMonth: String(localized: "A month")
        case .everyFewDays: String(localized: "Every few days")
        }
    }

    /// Where the choice starts before its own stepper or weekdays are touched.
    var start: HabitFrequency {
        switch self {
        case .everyDay: .everyDay
        case .someDays: .someDays(HabitFrequency.weekdays)
        case .aWeek: .timesAWeek(3)
        case .aMonth: .timesAMonth(4)
        case .everyFewDays: .everyFewDays(2)
        }
    }
}

extension HabitFrequency {
    var choice: HabitFrequencyChoice {
        switch self {
        case .everyDay: .everyDay
        case .someDays: .someDays
        case .timesAWeek: .aWeek
        case .timesAMonth: .aMonth
        case .everyFewDays: .everyFewDays
        }
    }

    /// The number its stepper turns, and how far. Nil without a stepper.
    var stepper: (value: Int, range: ClosedRange<Int>)? {
        switch self {
        case .everyDay, .someDays: nil
        case .timesAWeek(let count): (count, 1...max(7, count))
        case .timesAMonth(let count): (count, 1...max(31, count))
        case .everyFewDays(let days): (days, 2...max(30, days))
        }
    }

    func counting(_ value: Int) -> HabitFrequency {
        switch self {
        case .everyDay, .someDays: self
        case .timesAWeek: .timesAWeek(value)
        case .timesAMonth: .timesAMonth(value)
        case .everyFewDays: .everyFewDays(value)
        }
    }

    /// "3 a week", "Every 2 days".
    var text: String {
        switch self {
        case .everyDay, .someDays: choice.title
        case .timesAWeek(let count): String(localized: "\(count) a week")
        case .timesAMonth(let count): String(localized: "\(count) a month")
        case .everyFewDays(let days): String(localized: "Every \(days) days")
        }
    }
}

/// The three answers to "How much".
enum HabitAmountChoice: String, CaseIterable, Sendable {
    case justDone, amount, time

    var title: String {
        switch self {
        case .justDone: String(localized: "Just done")
        case .amount: String(localized: "Amount")
        case .time: String(localized: "Time")
        }
    }
}

extension HabitDayAmount {
    /// A plain count is stored as a number of times a day, not as a unit.
    static let timesUnit = "times"

    /// Edited in minutes for a time, else in the amount's own unit.
    var value: Double { Self.value(of: target) }
    var smallValue: Double? { small.map(Self.value(of:)) }

    var unit: String {
        switch target {
        case .quantitative(_, let unit): unit
        case .timed: "min"
        case .quota, .binary, .avoidance: Self.timesUnit
        }
    }

    var isTimed: Bool { if case .timed = target { true } else { false } }

    /// One tap of a stepper.
    var step: Double {
        switch unit.lowercased() {
        case "ml": 50
        case "steps": 500
        default: 1
        }
    }

    /// Half of the whole, or nil when nothing smaller is worth logging.
    var suggestedSmall: Double? {
        let half = (value / 2 / step).rounded(.down) * step
        return half >= step && half < value ? half : nil
    }

    /// The same kind of amount at another size. A small version that no longer
    /// fits under the whole becomes half of it, or goes.
    func resized(to newValue: Double) -> HabitDayAmount {
        var next = HabitDayAmount(target: Self.target(newValue, like: target))
        if let smallValue { next.setSmall(smallValue < next.value ? smallValue : next.suggestedSmall) }
        return next
    }

    func renamed(unit: String) -> HabitDayAmount {
        guard isTimed == false else { return self }
        let isCount = unit.trimmingCharacters(in: .whitespaces).lowercased() == Self.timesUnit
            && value == value.rounded() && (smallValue ?? 0).rounded() == smallValue ?? 0
        let kind: HabitTarget = isCount ? .quota(count: 1, period: .day) : .quantitative(value: 1, unit: unit)
        return HabitDayAmount(target: Self.target(value, like: kind), small: smallValue.map { Self.target($0, like: kind) })
    }

    mutating func setSmall(_ value: Double?) {
        small = value.map { Self.target($0, like: target) }
    }

    private static func value(of target: HabitTarget) -> Double {
        switch target {
        case .quantitative(let value, _): value
        case .quota(let count, _): Double(count)
        case .timed(let seconds): seconds / 60
        case .binary, .avoidance: 1
        }
    }

    private static func target(_ value: Double, like kind: HabitTarget) -> HabitTarget {
        switch kind {
        case .quantitative(_, let unit): .quantitative(value: value, unit: unit)
        case .quota: .quota(count: max(1, Int(value.rounded())), period: .day)
        case .timed: .timed(seconds: value * 60)
        case .binary, .avoidance: kind
        }
    }
}

/// What the form's controls read and write.
extension HabitEditorDraft {
    var isQuit: Bool { kind == .negative }

    var frequency: HabitFrequency {
        get { HabitFrequency(cadence: cadence, config: targetConfig) }
        set {
            newValue.apply(to: &cadence, config: &targetConfig)
            if isQuit, targetConfig.ruleTarget == .binary { targetConfig.target = .avoidance }
        }
    }

    /// A quit habit is about every day it is due, so it has no goal of so many
    /// days, unless it was saved with one.
    var frequencyChoices: [HabitFrequencyChoice] {
        HabitFrequencyChoice.allCases.filter { choice in
            isQuit == false || (choice != .aWeek && choice != .aMonth) || choice == frequency.choice
        }
    }

    var amountChoice: HabitAmountChoice {
        get {
            guard let amount = targetConfig.dayAmount else { return .justDone }
            return amount.isTimed ? .time : .amount
        }
        set {
            guard newValue != amountChoice else { return }
            switch newValue {
            case .justDone: targetConfig.dayAmount = nil
            case .amount: targetConfig.dayAmount = HabitDayAmount(target: .quota(count: 2, period: .day))
            case .time: targetConfig.dayAmount = HabitDayAmount(target: .timed(seconds: 10 * 60))
            }
        }
    }

    /// Yes-or-no habits have nothing smaller to log, and quit habits have no
    /// partial day.
    var offersSmallVersion: Bool {
        isQuit == false && targetConfig.dayAmount.map { $0.small != nil || $0.suggestedSmall != nil } ?? false
    }

    var hasSmallVersion: Bool {
        get { targetConfig.dayAmount?.small != nil }
        set {
            guard newValue != hasSmallVersion, var amount = targetConfig.dayAmount else { return }
            amount.setSmall(newValue ? amount.suggestedSmall : nil)
            targetConfig.dayAmount = amount
        }
    }

    /// Building and quitting ask for different things, so the target and any
    /// goal of so many days start again.
    mutating func setKind(_ newKind: AddHabitKind) {
        guard newKind != kind else { return }
        kind = newKind
        trackingMode = .dailyCheckIn
        targetConfig = HabitTargetConfig(target: newKind == .negative ? .avoidance : .binary)
    }

    /// 7:00 AM, until another time is picked.
    static let firstReminder = (hour: 7, minute: 0)

    /// The one reminder time. Turning it on or off also moves the habit's own
    /// time of day, which older versions edited apart from the reminder.
    var hasReminder: Bool {
        get { hasReminderWindow }
        set {
            guard newValue != hasReminder else { return }
            if newValue {
                setReminder(hour: Self.firstReminder.hour, minute: Self.firstReminder.minute)
            } else {
                clearReminderWindow()
                cadence = cadence.at(hour: nil, minute: nil)
            }
        }
    }

    var reminderDate: Date {
        get { HabitReminderWindowPickerCodec.date(fromHHmm: reminderWindowStart, fallbackMinutes: Self.firstReminder.hour * 60) }
        set {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            setReminder(hour: parts.hour ?? Self.firstReminder.hour, minute: parts.minute ?? 0)
        }
    }

    /// Only the start was ever scheduled; an old end time goes with the edit.
    mutating func setReminder(hour: Int, minute: Int) {
        reminderWindowStart = String(format: "%02d:%02d", hour, minute)
        reminderWindowEnd = ""
        cadence = cadence.at(hour: hour, minute: minute)
    }

    /// The config as saved: notes copied in, and an amount whose unit was
    /// cleared counts times.
    var targetConfigToSave: HabitTargetConfig {
        var config = targetConfig
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        config.notes = trimmed.isEmpty ? nil : trimmed
        if let amount = config.dayAmount, amount.unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            config.dayAmount = amount.value == amount.value.rounded()
                ? amount.renamed(unit: HabitDayAmount.timesUnit)
                : HabitDayAmount(target: .quantitative(value: amount.value, unit: HabitDayAmount.timesUnit))
        }
        return config
    }
}
