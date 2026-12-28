import LifeBoardDomain
import SwiftUI

/// Turns a habit's small version on. Yes-or-no habits and weekly goals have
/// nothing smaller to log, so they do not offer one.
struct HabitSmallVersionToggle: View {
    let target: HabitTarget
    @Binding var isOn: Bool

    var body: some View {
        if HabitAmountRule.target(for: target) != nil {
            Toggle("Small version", isOn: $isOn)
                .frame(minHeight: 44)
            Text("For hard days. This much keeps your streak.")
                .lifeboardFont(.meta)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        }
    }
}
