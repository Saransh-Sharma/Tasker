import LifeBoardTokens
import LifeBoardUI
import SwiftUI

enum NutritionMealFact {
    /// "2 × serving · 320 kcal". Unknown energy is left out.
    static func line(_ entry: NutritionLogEntry) -> String {
        let serving = "\(entry.quantity.formatted()) × \(entry.servingNameSnapshot)"
        return [serving, NutritionTotal([entry]).energyText].compactMap { $0 }.joined(separator: " · ")
    }
}

/// One clay card per meal slot, with its meals as rows. A row opens the meal.
struct NutritionMealSection: View {
    let slot: NutritionMealSlot
    let entries: [NutritionLogEntry]
    let onEdit: (NutritionLogEntry) -> Void
    let onRemove: (NutritionLogEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if entries.isEmpty {
                Text("Nothing logged")
                    .font(.subheadline)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            } else {
                VStack(spacing: 0) {
                    ForEach(entries) { entry in
                        if entry.id != entries.first?.id {
                            Divider().overlay(Color(SemanticColorTokens.foundationHairline))
                        }
                        NutritionMealRow(
                            entry: entry,
                            onEdit: { onEdit(entry) },
                            onRemove: { onRemove(entry) }
                        )
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .homeAmbientArtwork(.recentMeal)
        .lifeBoardWidgetGlass()
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(slot.displayName)
                .font(Typography.sectionTitle())
            Spacer(minLength: 0)
            if let energy = NutritionTotal(entries).energyText {
                Text(energy)
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
        }
    }
}

private struct NutritionMealRow: View {
    let entry: NutritionLogEntry
    let onEdit: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onEdit) { summary }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nutrition.meal.\(entry.id.uuidString)")
                .accessibilityAction(named: "Remove", onRemove)
            Menu {
                Button("Edit", systemImage: "pencil", action: onEdit)
                Button("Remove", systemImage: "trash", role: .destructive, action: onRemove)
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Actions for \(entry.foodNameSnapshot)")
        }
        .padding(.vertical, 8)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.foodNameSnapshot).font(.headline)
            Text(NutritionMealFact.line(entry))
                .font(.caption)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}
