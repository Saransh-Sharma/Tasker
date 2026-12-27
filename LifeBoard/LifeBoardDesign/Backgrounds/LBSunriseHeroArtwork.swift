import SwiftUI

struct HeroArtwork: View {
    struct Model: Equatable {
        let selectedDate: Date
        let asset: TimeOfDayHeaderAsset
        let isScrollActive: Bool
    }

    let model: Model
    var height: CGFloat
    @Environment(\.lifeBoardAtmosphereIsHosted) private var isAtmosphereHosted

    @Environment(PresentationPreferences.self) private var preferences: PresentationPreferences?
    @Environment(\.lifeBoardAtmosphereSnapshot) private var snapshot
    var body: some View {
        Group {
            if isAtmosphereHosted {
                Color.clear
            } else {
                AdaptiveAtmosphere(
                    snapshot: snapshot,
                    placement: .home,
                    requestedTier: preferences?.renderingTier ?? .enhanced3D,
                    comfortProfile: preferences?.comfortProfile ?? .balanced
                )
            }
        }
        .frame(height: height)
        .clipped()
        .accessibilityHidden(true)
    }
}
