import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Foods eaten lately. A tap logs the last serving again.
struct NutritionRecentMeals: View {
    let meals: [NutritionLogEntry]
    let onRepeat: (NutritionLogEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Log again")
                .lifeboardFont(.headline)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(meals) { chip($0) }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func chip(_ meal: NutritionLogEntry) -> some View {
        Button {
            onRepeat(meal)
        } label: {
            Text(meal.foodNameSnapshot)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
        }
        .buttonStyle(.lifeBoardChip)
        .accessibilityLabel("Log \(meal.foodNameSnapshot)")
        .accessibilityValue(NutritionMealFact.line(meal))
        .accessibilityIdentifier("nutrition.recent.\(meal.foodID.uuidString)")
    }
}
