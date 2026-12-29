import SwiftUI

/// Where the sun or moon rests, kept below the controls of the root header.
///
/// The body used to sit at a fixed fraction of the screen, which put the disc
/// behind the Eva button on every root. It moves down, never sideways: the
/// greeting owns the leading side.
nonisolated enum CelestialPlacement {
    /// Space between the header's controls and the top of the disc.
    static let clearance: CGFloat = 8
    /// The bright rim of the artwork, as a share of its square image.
    static let discShare: CGFloat = 0.29
    /// The disc stays above the far shore, unless clearing the controls
    /// needs the room.
    static let horizon: CGFloat = 0.46

    static func diameter(sceneWidth: CGFloat, daypart: CelestialPhase, placement: AtmospherePlacement = .home) -> CGFloat {
        let scale = AtmosphereDescriptor.descriptor(for: daypart).celestialScale * placement.celestialScaleMultiplier
        return min(520, max(140, sceneWidth * scale))
    }

    static func discRadius(sceneWidth: CGFloat, daypart: CelestialPhase, placement: AtmospherePlacement = .home) -> CGFloat {
        diameter(sceneWidth: sceneWidth, daypart: daypart, placement: placement) * discShare
    }

    /// The resting centre in scene coordinates.
    ///
    /// - Parameters:
    ///   - controlsMaxY: Bottom of the header's controls, or `nil` for a scene
    ///     without a root header, which keeps its painted anchor.
    ///   - drift: How far idle motion may lift the body above its rest.
    static func sunCentre(
        sceneSize: CGSize,
        controlsMaxY: CGFloat?,
        daypart: CelestialPhase,
        placement: AtmospherePlacement = .home,
        drift: CGFloat = 0
    ) -> CGPoint {
        let descriptor = AtmosphereDescriptor.descriptor(for: daypart)
        let x = sceneSize.width * descriptor.celestialAnchorX
        let anchored = sceneSize.height * (descriptor.celestialAnchorY + placement.celestialAnchorOffset)
        guard let controlsMaxY else { return CGPoint(x: x, y: anchored) }

        let lowest = controlsMaxY + clearance + drift
            + discRadius(sceneWidth: sceneSize.width, daypart: daypart, placement: placement)
        // The day's arc: midday stands highest, dawn and dusk lower.
        let peak = AtmosphereDescriptor.descriptor(for: .midday).celestialAnchorY
        let arc = sceneSize.height * max(0, descriptor.celestialAnchorY - peak)
        let y = min(max(anchored, lowest + arc), sceneSize.height * horizon)
        return CGPoint(x: x, y: max(lowest, y))
    }

    /// The point the water shader lights from, in 0...1 of the landscape. The
    /// shader mirrors its height across the shore and keeps its x, so the
    /// reflection stands under the disc.
    static func lightSource(for centre: CGPoint, sceneSize: CGSize, translation: CGFloat = 0) -> CGPoint {
        CGPoint(x: centre.x / sceneSize.width, y: (centre.y - translation) / sceneSize.height)
    }
}

extension AdaptiveAtmosphere {
    /// The resting centre for this scene, in the coordinates of its artwork
    /// band. Settings' inset preview has no header above it.
    func celestialCentre(band: CGFloat, scene: GeometryProxy) -> CGPoint {
        let controls = inset ? nil : clock?.headerControlsMaxY[placement]
        return CelestialPlacement.sunCentre(
            sceneSize: CGSize(width: band, height: scene.size.height),
            controlsMaxY: controls.map { $0 - scene.frame(in: .global).minY },
            daypart: snapshot.phase,
            placement: placement,
            drift: celestialAmplitude * placement.idleDriftScale * 0.72
        )
    }
}

extension View {
    /// Tells the sky behind a root where the header's controls end.
    func reportsHeaderControls(for placement: AtmospherePlacement) -> some View {
        modifier(HeaderControlsReporter(placement: placement))
    }
}

private struct HeaderControlsReporter: ViewModifier {
    let placement: AtmospherePlacement
    @Environment(\.ambientActivityClock) private var clock

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGFloat.self) { proxy in
            proxy.frame(in: .global).maxY.rounded(.up)
        } action: { maxY in
            clock?.setHeaderControls(maxY: maxY, for: placement)
        }
    }
}
