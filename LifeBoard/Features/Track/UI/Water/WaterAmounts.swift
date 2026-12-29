import Foundation

/// The unit water is shown and logged in. Records keep the unit they were
/// logged in, so changing this never rewrites one.
enum WaterUnit {
    static let choices: [HydrationUnit] = [.milliliters, .fluidOunces]
    static let defaultsKey = "lifeboard.track.waterUnit"

    static func load(from defaults: UserDefaults = .standard) -> HydrationUnit {
        defaults.string(forKey: defaultsKey).flatMap(HydrationUnit.init(rawValue:)) ?? .milliliters
    }

    static func save(_ unit: HydrationUnit, to defaults: UserDefaults = .standard) {
        defaults.set(unit.rawValue, forKey: defaultsKey)
    }

    static func symbol(_ unit: HydrationUnit) -> String {
        switch unit {
        case .milliliters: String(localized: "mL")
        case .liters: String(localized: "L")
        case .fluidOunces: String(localized: "fl oz")
        }
    }
}

/// Water in words, and the amounts its buttons offer.
enum WaterAmounts {
    /// "2,000 mL" from a stored total.
    static func text(milliliters: Double, in unit: HydrationUnit) -> String {
        text(HydrationMeasurementService.convert(milliliters, from: .milliliters, to: unit), unit)
    }

    /// "250 mL" from an amount already in `unit`.
    static func text(_ amount: Double, _ unit: HydrationUnit) -> String {
        let measured: UnitVolume = switch unit {
        case .milliliters: .milliliters
        case .liters: .liters
        case .fluidOunces: .fluidOunces
        }
        let digits = unit == .liters ? 1 : 0
        return Measurement(value: amount, unit: measured).formatted(.measurement(
            width: .abbreviated, usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0...digits))
        ))
    }

    /// "750", the first half of "750 of 2,000 mL".
    static func number(milliliters: Double, in unit: HydrationUnit) -> String {
        HydrationMeasurementService.convert(milliliters, from: .milliliters, to: unit)
            .formatted(.number.precision(.fractionLength(0)))
    }

    /// The last amount, then two more. Whole amounts in `unit`, so what a
    /// button says is exactly what it logs.
    static func buttons(last: HydrationLog?, in unit: HydrationUnit) -> [Double] {
        let presets: [Double] = unit == .fluidOunces ? [8, 16, 24] : [250, 500, 750]
        let repeated = last.map {
            max(1, HydrationMeasurementService.convert($0.amount, from: $0.unit, to: unit).rounded())
        }
        let first = repeated ?? presets[0]
        return [first] + presets.filter { $0 != first }.prefix(2)
    }

    /// The newest amount the person logged here. What Apple Health imported is
    /// some other device's habit, not theirs to repeat.
    static func last(in logs: [HydrationLog]) -> HydrationLog? {
        logs.filter { $0.source == .manual && $0.amount > 0 }
            .max { $0.timestamp < $1.timestamp }
    }

    /// The most one entry may hold.
    static func limit(in unit: HydrationUnit) -> Int {
        unit == .fluidOunces ? 170 : 5_000
    }
}
