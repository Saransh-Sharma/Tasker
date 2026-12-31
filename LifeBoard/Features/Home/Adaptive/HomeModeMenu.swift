import SwiftUI
import LifeBoardDomain

/// Home's mode in the display panel: Smart, Work, Personal or Low energy.
struct HomeModeMenu: View {
    @Binding var mode: DashboardMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Menu {
            Picker("Home mode", selection: Binding(
                get: { mode },
                set: { next in
                    Haptic.pick.play()
                    // Home reflows rather than snaps into the new mode.
                    withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) {
                        mode = next
                    }
                }
            )) {
                ForEach(DashboardMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(mode.title)
                    .lifeboardFont(.body)
                Spacer(minLength: 8)
                Image(systemName: "chevron.down")
                    .lifeboardFont(.meta)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Home mode, \(mode.title)")
        .accessibilityIdentifier("home.mode")
    }
}
