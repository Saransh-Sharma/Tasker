import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// One to five, none chosen until the person chooses one.
struct LevelChips: View {
    let selected: Int?
    let identifierPrefix: String
    /// What VoiceOver says for a level, such as "Energy 3 of 5".
    let spoken: (Int) -> String
    let onPick: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...5, id: \.self) { level in
                let isOn = selected == level
                Button { onPick(level) } label: {
                    Text(level.formatted())
                        .font(.subheadline.weight(isOn ? .bold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            Color(isOn
                                ? SemanticColorTokens.foundationSurfaceSelected
                                : SemanticColorTokens.foundationSurfaceRecessed),
                            in: Capsule()
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(spoken(level))
                .accessibilityAddTraits(isOn ? [.isSelected] : [])
                .accessibilityIdentifier("\(identifierPrefix).\(level)")
            }
        }
        .accessibilityElement(children: .contain)
    }
}
