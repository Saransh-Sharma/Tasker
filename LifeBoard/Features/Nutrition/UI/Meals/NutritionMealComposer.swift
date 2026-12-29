import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Logs a meal or edits a saved one: amounts for one serving, then how many.
struct NutritionMealComposer: View {
    let onSave: (NutritionMealDraft) -> Void
    @State private var draft: NutritionMealDraft
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    init(draft: NutritionMealDraft, onSave: @escaping (NutritionMealDraft) -> Void) {
        self.onSave = onSave
        _draft = State(initialValue: draft)
    }

    private var isEditing: Bool { draft.entry != nil }

    var body: some View {
        ComposerScaffold(
            title: isEditing ? String(localized: "Edit meal") : String(localized: "Log meal"),
            confirmTitle: isEditing ? String(localized: "Save") : String(localized: "Log"),
            isConfirmEnabled: draft.hasName,
            identifier: "nutrition.log.composer",
            onConfirm: save
        ) {
            NutritionFoodSection(draft: $draft)
            NutritionServingSection(quantity: $draft.quantity)
            NutritionAmountsSection(draft: $draft)
            if isEditing { NutritionTimeSection(loggedAt: $draft.loggedAt) }
            NutritionErrorSection(message: errorMessage)
        }
        .lifeBoardMotion(.contentInsertion, value: errorMessage)
    }

    private func save() {
        // Checked here so a wrong number keeps the sheet open.
        let isValid = isEditing ? (try? draft.edited()) != nil : (try? draft.meal()) != nil
        guard isValid else {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t save meal. Check the numbers.")
            return
        }
        onSave(draft)
        dismiss()
    }
}

private struct NutritionFoodSection: View {
    @Binding var draft: NutritionMealDraft

    var body: some View {
        ComposerSection("Food", ambientKind: .logMeal) {
            ComposerField(
                "Name",
                prompt: "Food name",
                text: $draft.name,
                showsLabel: false,
                identifier: "nutrition.log.name"
            )
            if let barcode = draft.barcode {
                Label(barcode, systemImage: "barcode.viewfinder")
                    .font(.lifeboard(.support))
                    .monospacedDigit()
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .accessibilityLabel("Barcode \(barcode)")
                    .accessibilityIdentifier("nutrition.log.barcode")
            }
            OptionRail(
                "Meal",
                selection: $draft.slot,
                values: NutritionMealSlot.allCases,
                identifierPrefix: "nutrition.log.slot",
                title: { $0.displayName }
            )
        }
    }
}

private struct NutritionServingSection: View {
    @Binding var quantity: Double

    var body: some View {
        ComposerSection("Servings") {
            ValueDrum(
                "Servings",
                value: $quantity,
                in: 0.25...20,
                step: 0.25,
                coarseStep: 1,
                unit: quantity == 1 ? String(localized: "serving") : String(localized: "servings"),
                fractionDigits: 2,
                identifier: "nutrition.log.quantity"
            )
        }
    }
}

private struct NutritionAmountsSection: View {
    @Binding var draft: NutritionMealDraft

    var body: some View {
        ComposerSection("Per serving", detail: String(localized: "Blank stays unknown.")) {
            ComposerField(
                "Calories", prompt: "kcal", text: amount(.calories),
                keyboard: .decimalPad, identifier: "nutrition.log.calories"
            )
            ComposerField("Protein", prompt: "grams", text: amount(.protein), keyboard: .decimalPad)
            ComposerField("Carbohydrates", prompt: "grams", text: amount(.carbohydrate), keyboard: .decimalPad)
            ComposerField("Fat", prompt: "grams", text: amount(.fat), keyboard: .decimalPad)
            if draft.entry == nil {
                ComposerField("Serving weight", prompt: "grams", text: $draft.servingGrams, keyboard: .decimalPad)
            }
        }
    }

    private func amount(_ field: NutritionField) -> Binding<String> {
        Binding(
            get: { draft.amounts[field] ?? "" },
            set: { draft.amounts[field] = $0 }
        )
    }
}

private struct NutritionTimeSection: View {
    @Binding var loggedAt: Date

    var body: some View {
        ComposerSection("Eaten") {
            DateCapsuleRow("Time", selection: $loggedAt, maximum: Date(), identifier: "nutrition.log.time")
        }
    }
}

private struct NutritionErrorSection: View {
    let message: String?

    var body: some View {
        if let message {
            ComposerSection {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.lifeboard(.support))
                    .foregroundStyle(Color.lifeboard(.statusWarning))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
