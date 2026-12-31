import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Logs a meal or edits a saved one: amounts for one serving, then how many.
struct NutritionMealComposer: View {
    let onSave: ([NutritionMealDraft]) async -> Bool
    @State private var isSaving = false
    @State private var draft: NutritionMealDraft
    @State private var extras: [NutritionMealDraft] = []
    @State private var expandedID: UUID?
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    init(draft: NutritionMealDraft, onSave: @escaping ([NutritionMealDraft]) async -> Bool) {
        self.onSave = onSave
        _draft = State(initialValue: draft)
    }

    private var isEditing: Bool { draft.entry != nil }

    var body: some View {
        ComposerScaffold(
            title: isEditing ? String(localized: "Edit meal") : String(localized: "Log meal"),
            confirmTitle: isEditing ? String(localized: "Save") : (extras.isEmpty ? String(localized: "Log") : String(localized: "Save meal")),
            isConfirmEnabled: draft.hasName && extras.allSatisfy(\.hasName) && !isSaving,
            identifier: "nutrition.log.composer",
            onConfirm: save
        ) {
            if extras.isEmpty {
                NutritionFoodSection(draft: $draft)
                NutritionServingSection(quantity: $draft.quantity)
                NutritionAmountsSection(draft: $draft)
            } else {
                OptionRail(
                    "Meal", selection: $draft.slot, values: NutritionMealSlot.allCases,
                    identifierPrefix: "nutrition.log.slot", title: { $0.displayName }
                )
                reviewedItem($draft, canRemove: false)
                ForEach($extras) { $item in reviewedItem($item, canRemove: true) }
            }
            if isEditing {
                NutritionTimeSection(loggedAt: $draft.loggedAt)
            } else {
                Button {
                    let next = NutritionMealDraft()
                    extras.append(next)
                    expandedID = next.id
                } label: {
                    Label("Add food", systemImage: "plus")
                }
                .accessibilityIdentifier("nutrition.log.addFood")
            }
            NutritionErrorSection(message: errorMessage)
        }
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
        .lifeBoardMotion(.contentInsertion, value: errorMessage)
    }

    private func reviewedItem(_ item: Binding<NutritionMealDraft>, canRemove: Bool) -> some View {
        let value = item.wrappedValue
        let id = value.id
        return DisclosureGroup(isExpanded: Binding(
            get: { expandedID == id },
            set: { expandedID = $0 ? id : nil }
        )) {
            NutritionFoodSection(draft: item, showsSlot: false)
            NutritionServingSection(quantity: item.quantity)
            NutritionAmountsSection(draft: item)
            if canRemove {
                Button("Remove food", role: .destructive) {
                    extras.removeAll { $0.id == id }
                    expandedID = nil
                }
            }
        } label: {
            HStack {
                Text(value.hasName ? value.name : String(localized: "Name this food"))
                Spacer()
                Text("× \(value.quantity.formatted())").monospacedDigit()
            }
        }
    }

    private func save() {
        let items = [draft] + extras
        if let invalid = items.first(where: {
            isEditing ? (try? $0.edited()) == nil : (try? $0.meal()) == nil
        }) {
            Haptic.fail.play()
            expandedID = invalid.id
            errorMessage = String(localized: "Check the serving and amounts.")
            return
        }
        guard !isSaving else { return }
        isSaving = true
        Task {
            if await onSave(items) { dismiss() }
            else { errorMessage = String(localized: "Couldn’t save meal. Try again.") }
            isSaving = false
        }
    }
}

private struct NutritionFoodSection: View {
    @Binding var draft: NutritionMealDraft
    var showsSlot = true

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
            if showsSlot {
                OptionRail(
                    "Meal", selection: $draft.slot, values: NutritionMealSlot.allCases,
                    identifierPrefix: "nutrition.log.slot", title: { $0.displayName }
                )
            }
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
