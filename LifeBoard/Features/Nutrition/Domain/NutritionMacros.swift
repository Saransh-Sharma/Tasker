import Foundation

/// The four values a person can type for a food.
public enum NutritionField: String, Codable, CaseIterable, Hashable, Sendable {
    case calories
    case protein
    case carbohydrate
    case fat
}

public struct NutritionMacros: Codable, Hashable, Sendable {
    public var calories: Double
    public var proteinGrams: Double
    public var carbohydrateGrams: Double
    public var fatGrams: Double
    public var fiberGrams: Double?
    public var sodiumMilligrams: Double?
    /// Values left blank. Their number above is 0 and means nothing, so read
    /// them through `value(_:)`. `nil` when every value is known, which is also
    /// how records written before blanks were kept decode.
    public private(set) var unknownFields: Set<NutritionField>?

    public init(
        calories: Double,
        proteinGrams: Double,
        carbohydrateGrams: Double,
        fatGrams: Double,
        fiberGrams: Double? = nil,
        sodiumMilligrams: Double? = nil
    ) throws {
        let required = [calories, proteinGrams, carbohydrateGrams, fatGrams]
        guard required.allSatisfy({ $0.isFinite && $0 >= 0 }),
              fiberGrams.map({ $0.isFinite && $0 >= 0 }) ?? true,
              sodiumMilligrams.map({ $0.isFinite && $0 >= 0 }) ?? true else {
            throw NutritionError.invalidMacros
        }
        self.calories = calories
        self.proteinGrams = proteinGrams
        self.carbohydrateGrams = carbohydrateGrams
        self.fatGrams = fatGrams
        self.fiberGrams = fiberGrams
        self.sodiumMilligrams = sodiumMilligrams
        unknownFields = nil
    }

    /// `nil` is a value nobody entered.
    public init(entered values: [NutritionField: Double]) throws {
        try self.init(
            calories: values[.calories] ?? 0,
            proteinGrams: values[.protein] ?? 0,
            carbohydrateGrams: values[.carbohydrate] ?? 0,
            fatGrams: values[.fat] ?? 0
        )
        let unknown = Set(NutritionField.allCases.filter { values[$0] == nil })
        unknownFields = unknown.isEmpty ? nil : unknown
    }

    /// `nil` when the value is unknown, never 0.
    public func value(_ field: NutritionField) -> Double? {
        if unknownFields?.contains(field) == true { return nil }
        return switch field {
        case .calories: calories
        case .protein: proteinGrams
        case .carbohydrate: carbohydrateGrams
        case .fat: fatGrams
        }
    }

    public func scaled(by factor: Double) throws -> Self {
        guard factor.isFinite, factor > 0 else { throw NutritionError.invalidServing }
        var scaled = try Self(
            calories: calories * factor,
            proteinGrams: proteinGrams * factor,
            carbohydrateGrams: carbohydrateGrams * factor,
            fatGrams: fatGrams * factor,
            fiberGrams: fiberGrams.map { $0 * factor },
            sodiumMilligrams: sodiumMilligrams.map { $0 * factor }
        )
        scaled.unknownFields = unknownFields
        return scaled
    }
}

/// Several meals added up. Unknown values are skipped, and the sum says so.
public struct NutritionTotal: Equatable, Sendable {
    private var sums: [NutritionField: Double] = [:]
    /// Known for some meals and not for others.
    public private(set) var partialFields: Set<NutritionField> = []
    /// True when any meal has any unknown value.
    public let isPartial: Bool

    public init(_ meals: [NutritionMacros]) {
        isPartial = meals.contains { $0.unknownFields != nil }
        for field in NutritionField.allCases {
            let known = meals.compactMap { $0.value(field) }
            guard known.isEmpty == false else { continue }
            sums[field] = known.reduce(0, +)
            if known.count < meals.count { partialFields.insert(field) }
        }
    }

    public init(_ entries: [NutritionLogEntry]) {
        self.init(entries.map(\.resolvedMacrosSnapshot))
    }

    /// `nil` when no meal has this value.
    public func value(_ field: NutritionField) -> Double? { sums[field] }

    /// "943 kcal", or "943 kcal · partial".
    public var energyText: String? {
        guard let calories = value(.calories) else { return nil }
        let amount = calories.formatted(.number.precision(.fractionLength(0)))
        return partialFields.contains(.calories)
            ? String(localized: "\(amount) kcal · partial")
            : String(localized: "\(amount) kcal")
    }
}

public extension HealthFirstNutritionSummaryResolver {
    static func resolve(
        health snapshot: HealthMetricsSnapshot?,
        local: NutritionMacros,
        localUpdatedAt: Date? = nil
    ) -> NutritionSummaryProjection {
        resolve(health: snapshot, local: NutritionTotal([local]), localUpdatedAt: localUpdatedAt)
    }
}
