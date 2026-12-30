import LifeBoardTokens
import SwiftUI

/// The one title of a screen on `FeatureScenicCanvas`. It keeps paper ink: the
/// canvas stays thick enough to read it at night (`SceneryPaper`).
struct SceneryTitle: View {
    private let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(Typography.screenTitle())
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .fixedSize(horizontal: false, vertical: true)
            .background { ScenicReadingLight(inverse: false, wide: true) }
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// Names the screen for the back menu and VoiceOver without drawing the
    /// name in the bar as well: a `SceneryTitle` already shows it.
    func titleShownInContent(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityHidden(true)
                }
            }
    }
}
