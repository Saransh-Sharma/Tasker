import Foundation

/// What the meal composer holds: amounts for one serving, and how many.
struct NutritionMealDraft: Equatable, Identifiable, Sendable {
    /// Macros are stored per 100 g. A serving of unknown weight stands on that
    /// basis under this name.
    private static let unweighedServing = "serving"
    private static let basisGrams = 100.0

    let id = UUID()
    private let newFoodID = UUID()
    private let newServingID = UUID()
    var name: String
    var amounts: [NutritionField: String]
    /// Blank when the serving was never weighed.
    var servingGrams: String
    var quantity: Double
    var slot: NutritionMealSlot
    var loggedAt: Date
    /// Kept from a scan, so the next scan of this code finds the food.
    var barcode: String?
    let provenance: NutritionLogProvenance
    let food: FoodItem?
    /// The saved meal this edits.
    let entry: NutritionLogEntry?

    init(
        food: FoodItem? = nil,
        name: String? = nil,
        barcode: String? = nil,
        provenance: NutritionLogProvenance = .manual,
        now: Date = Date()
    ) {
        let serving = food?.servings.first
        let isWeighed = serving.map {
            $0.name != Self.unweighedServing || $0.grams != Self.basisGrams
        } ?? false
        self.name = food?.name ?? name ?? ""
        amounts = Self.amounts(food.flatMap {
            try? $0.resolvedMacros(grams: serving?.grams ?? Self.basisGrams)
        })
        servingGrams = isWeighed ? Self.text(serving?.grams) : ""
        quantity = 1
        slot = .likely(at: now)
        loggedAt = now
        self.barcode = barcode ?? food?.barcode
        self.provenance = provenance
        self.food = food
        entry = nil
    }

    init(editing entry: NutritionLogEntry) {
        name = entry.foodNameSnapshot
        amounts = Self.amounts(try? entry.resolvedMacrosSnapshot.scaled(by: 1 / entry.quantity))
        servingGrams = ""
        quantity = entry.quantity
        slot = entry.mealSlot
        loggedAt = entry.loggedAt
        barcode = nil
        provenance = entry.provenance
        food = nil
        self.entry = entry
    }

    var hasName: Bool { name.nutritionTrimmed != nil }

    /// The food to keep in the library and the serving that was eaten.
    func meal(at date: Date = Date()) throws -> (food: FoodItem, serving: FoodServingDefinition) {
        let weighed = try Self.number(servingGrams)
        let grams = weighed ?? Self.basisGrams
        guard grams > 0 else { throw NutritionError.invalidServing }
        let serving = try FoodServingDefinition(
            id: food?.servings.first?.id ?? newServingID,
            name: weighed.map { "\(Self.text($0)) g" } ?? Self.unweighedServing,
            grams: grams
        )
        let item = try FoodItem(
            id: food?.id ?? newFoodID,
            name: name,
            brand: food?.brand,
            barcode: barcode,
            macrosPer100Grams: macrosPerServing().scaled(by: Self.basisGrams / grams),
            servings: [serving],
            source: food?.source ?? .userCreated,
            externalReference: food?.externalReference,
            isFavorite: food?.isFavorite ?? false,
            createdAt: food?.createdAt ?? date,
            updatedAt: date
        )
        return (item, serving)
    }

    /// The edited meal under its own identity. The food library is untouched.
    func edited(at date: Date = Date()) throws -> NutritionLogEntry {
        guard let entry, let name = name.nutritionTrimmed else { throw NutritionError.recordNotFound }
        var macros = try macrosPerServing().scaled(by: quantity)
        let factor = quantity / entry.quantity
        macros.fiberGrams = entry.resolvedMacrosSnapshot.fiberGrams.map { $0 * factor }
        macros.sodiumMilligrams = entry.resolvedMacrosSnapshot.sodiumMilligrams.map { $0 * factor }
        return try NutritionLogEntry(
            id: entry.id,
            foodID: entry.foodID,
            foodNameSnapshot: name,
            mealSlot: slot,
            quantity: quantity,
            servingNameSnapshot: entry.servingNameSnapshot,
            servingGramsSnapshot: entry.servingGramsSnapshot,
            resolvedMacrosSnapshot: macros,
            loggedAt: loggedAt,
            capturedTimeZoneIdentifier: entry.capturedTimeZoneIdentifier,
            note: entry.note,
            recipeID: entry.recipeID,
            mealTemplateID: entry.mealTemplateID,
            provenance: entry.provenance,
            sourceReference: entry.sourceReference,
            createdAt: entry.createdAt,
            updatedAt: date
        )
    }

    private func macrosPerServing() throws -> NutritionMacros {
        var values: [NutritionField: Double] = [:]
        for field in NutritionField.allCases {
            values[field] = try Self.number(amounts[field] ?? "")
        }
        return try NutritionMacros(entered: values)
    }

    /// Blank is `nil`: unknown, not 0.
    static func number(_ text: String) throws -> Double? {
        guard let trimmed = text.nutritionTrimmed else { return nil }
        guard let value = Double(trimmed.replacingOccurrences(of: ",", with: ".")),
              value.isFinite, value >= 0 else { throw NutritionError.invalidMacros }
        return value
    }

    private static func amounts(_ macros: NutritionMacros?) -> [NutritionField: String] {
        Dictionary(uniqueKeysWithValues: NutritionField.allCases.map { ($0, text(macros?.value($0))) })
    }

    private static func text(_ value: Double?) -> String {
        value.map {
            $0.formatted(.number.grouping(.never).precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US_POSIX")))
        } ?? ""
    }
}

extension NutritionLogEntry {
    /// The same food, serving and amounts, eaten again now.
    func repeated(at date: Date) throws -> NutritionLogEntry {
        try NutritionLogEntry(
            id: UUID(),
            foodID: foodID,
            foodNameSnapshot: foodNameSnapshot,
            mealSlot: .likely(at: date),
            quantity: quantity,
            servingNameSnapshot: servingNameSnapshot,
            servingGramsSnapshot: servingGramsSnapshot,
            resolvedMacrosSnapshot: resolvedMacrosSnapshot,
            loggedAt: date,
            capturedTimeZoneIdentifier: TimeZone.autoupdatingCurrent.identifier,
            note: nil,
            recipeID: recipeID,
            provenance: .foodLibrary,
            sourceReference: sourceReference,
            createdAt: date,
            updatedAt: date
        )
    }
}

extension Array where Element == NutritionLogEntry {
    /// The last meal of each food, newest first.
    func lastMealPerFood(limit: Int) -> [NutritionLogEntry] {
        var seen = Set<UUID>()
        return Array(sorted { $0.loggedAt > $1.loggedAt }.filter { seen.insert($0.foodID).inserted }.prefix(limit))
    }
}
