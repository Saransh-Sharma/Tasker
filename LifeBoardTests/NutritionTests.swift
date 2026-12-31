import XCTest
@testable import LifeBoard

@MainActor
final class NutritionTests: XCTestCase {
    private let repository = InMemoryNutritionRepository()
    private lazy var store = NutritionTimelineStore(repository: repository)

    private func draft(_ name: String, calories: String = "", protein: String = "") -> NutritionMealDraft {
        var draft = NutritionMealDraft(name: name)
        draft.amounts[.calories] = calories
        draft.amounts[.protein] = protein
        return draft
    }

    func testMealValidationRetryAndUndoCoverEveryServing() async throws {
        var soup = draft("Soup", calories: "300")
        soup.slot = .dinner
        var side = draft("Bread", calories: "bad")
        let refused = await store.saveMeal([soup, side])
        XCTAssertFalse(refused)
        let before = await repository.logs(from: nil, to: nil)
        XCTAssertTrue(before.isEmpty)
        let library = await repository.foods(query: "")
        XCTAssertTrue(library.isEmpty)
        side.amounts[.calories] = "80"
        side.quantity = 1.5
        for _ in 0..<2 {
            let saved = await store.saveMeal([soup, side])
            XCTAssertTrue(saved)
            XCTAssertEqual(store.entries.count, 2)
            XCTAssertEqual(Set(store.entries.map(\.id)), [soup.id, side.id])
            XCTAssertTrue(store.entries.allSatisfy { $0.mealSlot == .dinner && $0.loggedAt == soup.loggedAt })
            XCTAssertEqual(store.summary.calories, 420)
            XCTAssertTrue(store.goals.isEmpty)
        }
        store.receipts.hide()
        await store.receipts.undo()
        XCTAssertTrue(store.entries.isEmpty)
    }

    func testBlankIsUnknownNotZero() async throws {
        await store.save(draft("Soup", calories: "300", protein: "0"))
        let soup = try XCTUnwrap(store.entries.first).resolvedMacrosSnapshot
        XCTAssertEqual(soup.value(.calories), 300)
        XCTAssertEqual(soup.value(.protein), 0, "A typed 0 is a known 0")
        XCTAssertNil(soup.value(.fat))

        await store.save(draft("Bread", protein: "4"))
        XCTAssertEqual(store.summary.calories, 300)
        XCTAssertEqual(store.summary.proteinGrams, 4)
        XCTAssertNil(store.summary.fatGrams)
        XCTAssertTrue(store.summary.isPartial)
        XCTAssertEqual(store.summary.partialFields, [.calories])
        XCTAssertEqual(NutritionTotal(store.entries).energyText, "300 kcal · partial")
    }

    func testUnknownSurvivesStorageAndOldRecordsStayKnown() throws {
        let macros = try NutritionMacros(entered: [.calories: 120])
        let decoded = try JSONDecoder().decode(NutritionMacros.self, from: JSONEncoder().encode(macros))
        XCTAssertEqual(decoded, macros)
        XCTAssertNil(try decoded.scaled(by: 2).value(.protein))

        let old = Data(#"{"calories":0,"proteinGrams":1,"carbohydrateGrams":2,"fatGrams":3}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(NutritionMacros.self, from: old).value(.calories), 0)
    }

    func testUnknownBarcodeKeepsTheCode() async throws {
        let code = "5012345678900"
        let scanned = await store.draft(scanned: code)
        var meal = try XCTUnwrap(scanned)
        XCTAssertEqual(meal.barcode, code)
        XCTAssertEqual(meal.name, "")

        meal.name = "Oat bar"
        meal.amounts[.calories] = "190"
        await store.save(meal)

        let again = await store.draft(scanned: code)
        XCTAssertEqual(again?.name, "Oat bar")
        XCTAssertEqual(again?.amounts[.calories], "190")
        XCTAssertEqual(again?.amounts[.fat], "", "Still unknown")
    }

    func testRecentLogsInOneTap() async throws {
        var oats = draft("Oats", calories: "150")
        oats.quantity = 2
        await store.save(oats)
        let recent = try XCTUnwrap(store.recentMeals.first)

        await store.logAgain(recent)
        XCTAssertEqual(store.entries.count, 2)
        XCTAssertEqual(store.entries.map(\.quantity), [2, 2])
        XCTAssertEqual(store.summary.calories, 600)
        XCTAssertEqual(store.recentMeals.count, 1, "One chip per food")

        // `ReceiptBar` hides itself before its Undo runs.
        store.receipts.hide()
        await store.receipts.undo()
        XCTAssertEqual(store.entries.map(\.id), [recent.id])
    }

    func testAmountsArePerServing() async throws {
        var meal = draft("Rice", calories: "90")
        meal.servingGrams = "45"
        meal.quantity = 3
        await store.save(meal)
        let entry = try XCTUnwrap(store.entries.first)
        XCTAssertEqual(entry.resolvedMacrosSnapshot.calories, 270, accuracy: 0.001)
        XCTAssertEqual(entry.servingNameSnapshot, "45 g")

        let foods = await repository.foods(query: "Rice")
        let prefilled = NutritionMealDraft(food: try XCTUnwrap(foods.first))
        XCTAssertEqual(prefilled.amounts[.calories], "90")
        XCTAssertEqual(prefilled.servingGrams, "45")
    }

    func testASavedMealCanBeEditedAndPutBack() async throws {
        await store.save(draft("Soup", calories: "300", protein: "8"))
        let before = try XCTUnwrap(store.entries.first)

        var edit = NutritionMealDraft(editing: before)
        edit.quantity = 2
        edit.amounts[.protein] = ""
        edit.slot = .dinner
        await store.save(edit)
        let after = try XCTUnwrap(store.entries.first)
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertEqual(after.id, before.id)
        XCTAssertEqual(after.resolvedMacrosSnapshot.value(.calories), 600)
        XCTAssertNil(after.resolvedMacrosSnapshot.value(.protein))
        XCTAssertEqual(after.mealSlot, .dinner)

        store.receipts.hide()
        await store.receipts.undo()
        XCTAssertEqual(store.entries, [before])
    }

    func testARemovedMealComesBackAfterTheReceiptHides() async throws {
        await store.save(draft("Soup", calories: "300"))
        let soup = try XCTUnwrap(store.entries.first)
        await store.delete(soup)
        XCTAssertTrue(store.entries.isEmpty)
        store.receipts.hide()
        await store.receipts.undo()
        XCTAssertEqual(store.entries, [soup])
    }

    func testTheTileNamesTheTarget() async throws {
        await store.save(draft("Lunch", calories: "943"))
        let logs = store.entries
        XCTAssertEqual(TrackAreaFacts.nutrition(logs: logs, hidesCalories: false), "943 kcal")
        XCTAssertEqual(TrackAreaFacts.nutrition(logs: logs, target: 2_150, hidesCalories: false), "943 kcal · of 2,150")
        await store.save(draft("Tea"))
        XCTAssertEqual(
            TrackAreaFacts.nutrition(logs: store.entries, target: 2_150, hidesCalories: false),
            "943 kcal · partial"
        )
    }

    func testATargetNobodyTypedCannotBeSaved() throws {
        var draft = NutritionTargetDraft(existing: nil)
        XCTAssertTrue(draft.amounts.values.allSatisfy(\.isEmpty))
        XCTAssertNil(draft.macros)
        draft.amounts[.calories] = "0"
        XCTAssertNil(draft.macros)
        draft.amounts[.calories] = "2150"
        let target = try XCTUnwrap(draft.macros)
        XCTAssertEqual(target.value(.calories), 2_150)
        XCTAssertNil(target.value(.protein), "Blank is no target, not 0")
        XCTAssertEqual(NutritionTargetDraft(existing: target).amounts[.calories], "2150")
        draft.amounts[.fat] = "6x"
        XCTAssertNil(draft.macros)
    }

    func testAWrongNumberIsRefused() {
        XCTAssertThrowsError(try draft("Soup", calories: "3x").meal())
        XCTAssertEqual(try NutritionMealDraft.number("1,5"), 1.5)
        XCTAssertNil(try NutritionMealDraft.number(" "))
    }
}
