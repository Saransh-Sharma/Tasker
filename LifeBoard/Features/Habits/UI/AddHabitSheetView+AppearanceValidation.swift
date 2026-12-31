import SwiftUI

struct HabitInlineError: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .lifeboardFont(.headline)
                .foregroundStyle(Color.lifeboard.statusWarning)
            Text(message)
                .font(.lifeboard(.callout))
                .foregroundStyle(Color.lifeboard.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.lifeboard.surfacePrimary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.lifeboard.statusWarning.opacity(0.35), lineWidth: 1)
        )
        .accessibilityIdentifier("addHabit.validationMessage")
    }
}
