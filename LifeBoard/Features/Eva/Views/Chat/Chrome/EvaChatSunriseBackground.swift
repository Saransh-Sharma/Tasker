import SwiftUI

struct EvaChatSunriseBackground: View {
    var isStreaming: Bool = false
    @Environment(\.ambientActivityClock) private var clock
    @State private var streamID = UUID()
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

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
                    placement: .eva,
                    requestedTier: preferences?.renderingTier ?? .enhanced3D,
                    comfortProfile: preferences?.comfortProfile ?? .balanced
                )
            }
        }
        .overlay {
            let paper = EvaChatSunriseGlass.canvasMid
            if reduceTransparency || contrast == .increased {
                paper
            } else {
                LinearGradient(stops: [
                    .init(color: paper.opacity(0.02), location: 0),
                    .init(color: paper.opacity(0.88), location: 0.26),
                    .init(color: paper.opacity(0.96), location: 0.70),
                    .init(color: paper.opacity(0.46), location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .onChange(of: isStreaming, initial: true) { _, value in clock?.setStream(streamID, active: value) }
        .onDisappear { clock?.setStream(streamID, active: false) }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// Sheets borrow the presenting window's light. Avoid a second landscape
/// and keep the full canvas under assistant text.
struct EvaSheetPaint: View {
    var body: some View {
        EvaChatSunriseGlass.canvasMid
            .overlay(alignment: .top) {
                Color.clear.featureHeaderArtwork(.eva).frame(height: 134).opacity(0.55)
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}
