import SwiftUI

/// Sets the daily nutrition target.
///
/// `NutritionGoal` had a Core Data entity, a repository write, and a read into
/// the timeline store — but no way anywhere in the app to create one, so the
/// value was permanently nil and every nutrition surface had nothing to measure
/// against. This is the missing editor.
struct NutritionGoalComposer: View {
    let existing: NutritionGoal?
    let onSave: (NutritionMacros) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var target: NutritionTargetDraft

    init(existing: NutritionGoal?, onSave: @escaping (NutritionMacros) -> Void) {
        self.existing = existing
        self.onSave = onSave
        _target = State(initialValue: NutritionTargetDraft(existing: existing?.targetMacros))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Daily target") {
                    row("Energy", .calories, unit: "kcal")
                    row("Protein", .protein, unit: "g")
                    row("Carbs", .carbohydrate, unit: "g")
                    row("Fat", .fat, unit: "g")
                }

                Section {
                    Text("Used to show progress.")
                        .font(.footnote)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                }
            }
            // The warm canvas behind the grouped list, not the system's pure white
            // (light) or pure black (dark) grouped background.
            .scrollContentBackground(.hidden)
            .background { GrainedCanvas() }
            .lifeBoardFormSurface()
            .navigationTitle(existing == nil ? String(localized: "Set target") : String(localized: "Edit target"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(target.macros == nil)
                        .accessibilityIdentifier("nutrition.goal.save")
                }
            }
        }
    }

    private func row(_ title: String, _ field: NutritionField, unit: String) -> some View {
        HStack {
            Text(title)
            TextField(unit, text: Binding(
                get: { target.amounts[field] ?? "" },
                set: { target.amounts[field] = $0 }
            ))
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .padKeyboard(.decimalPad)
            .accessibilityLabel("\(title) in \(unit)")
            .accessibilityIdentifier("nutrition.goal.\(title.lowercased())")
            Text(unit)
                .foregroundStyle(Color.lifeboard(.textSecondary))
        }
        .frame(minHeight: 44)
    }

    private func save() {
        guard let macros = target.macros else { return }
        onSave(macros)
        dismiss()
    }
}

/// The target being typed. It opens empty or on the saved one, because a
/// number nobody chose must not be one tap from being the target.
struct NutritionTargetDraft: Equatable {
    var amounts: [NutritionField: String]

    init(existing: NutritionMacros?) {
        amounts = Dictionary(uniqueKeysWithValues: NutritionField.allCases.map { field in
            (field, existing?.value(field).map(GoalNumber.text) ?? "")
        })
    }

    /// `nil` until something above 0 is typed, or while a number is not one.
    /// A blank stays unknown.
    var macros: NutritionMacros? {
        var values: [NutritionField: Double] = [:]
        for (field, text) in amounts {
            guard let value = try? NutritionMealDraft.number(text) else {
                if text.nutritionTrimmed == nil { continue }
                return nil
            }
            values[field] = value
        }
        guard values.values.contains(where: { $0 > 0 }) else { return nil }
        return try? NutritionMacros(entered: values)
    }
}
