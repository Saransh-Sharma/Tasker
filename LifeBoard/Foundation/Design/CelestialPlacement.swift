import SwiftUI

/// Where the sun or moon rests, kept below the controls of the root header.
///
/// The body used to sit at a fixed fraction of the screen, which put the disc
/// behind the Eva button on every root. It rests under the controls when there
/// is sky there. On a phone the first card starts right below them, so the disc
/// moves into the gap between the header's words and its controls instead.
nonisolated enum CelestialPlacement {
    /// Space between the header's controls and the top of the disc.
    static let clearance: CGFloat = 8
    /// The bright rim of the artwork, as a share of its square image.
    static let discShare: CGFloat = 0.29
    /// The disc stays above the far shore, unless clearing the controls
    /// needs the room.
    static let horizon: CGFloat = 0.46

    /// The smallest disc: 48 pt across, a little larger than a header button.
    static let minimumRadius: CGFloat = 24

    /// What the root header leaves free, in scene coordinates.
    struct HeaderSpace: Equatable {
        var controls: CGRect
        /// Where the title and the date line end.
        var wordsMaxX: CGFloat
        /// The edge of the safe area above the header.
        var minY: CGFloat
        /// Where content below the header may start.
        var contentMinY: CGFloat
    }

    struct Rest: Equatable {
        var centre: CGPoint
        var radius: CGFloat
        /// The square image that draws a disc of this radius.
        var diameter: CGFloat { radius / CelestialPlacement.discShare }
    }

    /// Where the disc rests and how large it is.
    ///
    /// - Parameter drift: How far idle motion moves the disc each way.
    static func rest(
        sceneSize: CGSize,
        header: HeaderSpace?,
        daypart: CelestialPhase,
        placement: AtmospherePlacement = .home,
        drift: CGSize = .zero
    ) -> Rest {
        let full = discRadius(sceneWidth: sceneSize.width, daypart: daypart, placement: placement)
        let below = Rest(centre: sunCentre(
            sceneSize: sceneSize, controlsMaxY: header?.controls.maxY,
            daypart: daypart, placement: placement, drift: drift.height
        ), radius: full)
        guard let header, visibleShare(of: below, above: header.contentMinY) < 0.5 else { return below }

        // Beside the controls. Midday clears the content; the lowest daypart
        // sets up to half a radius behind it, which leaves 80% in view.
        let left = header.wordsMaxX + clearance + drift.width
        let right = header.controls.minX - clearance - drift.width
        let floor = header.contentMinY - drift.height
        let sink = 0.5 * arcShare(of: daypart)
        let radius = min(full, (right - left) / 2, (floor - header.minY - drift.height) / (2 - sink))
        guard radius >= minimumRadius else {
            // Words fill the header: the smallest disc, just under the controls.
            let small = min(full, minimumRadius)
            return Rest(centre: CGPoint(
                x: below.centre.x, y: header.controls.maxY + clearance + drift.height + small
            ), radius: small)
        }
        return Rest(centre: CGPoint(
            x: max(left + radius, min(below.centre.x, right - radius)),
            y: floor - radius * (1 - sink)
        ), radius: radius)
    }

    /// How much of the disc stands above a line, from 0 to 1.
    static func visibleShare(of rest: Rest, above line: CGFloat) -> CGFloat {
        let depth = min(1, max(-1, (line - rest.centre.y) / rest.radius))
        return 0.5 + (asin(depth) + depth * (1 - depth * depth).squareRoot()) / .pi
    }

    /// 0 at midday, 1 at the lowest daypart.
    private static func arcShare(of daypart: CelestialPhase) -> CGFloat {
        let peak = AtmosphereDescriptor.descriptor(for: .midday).celestialAnchorY
        let lowest = AtmosphereDescriptor.descriptor(for: .goldenHour).celestialAnchorY
        let anchor = AtmosphereDescriptor.descriptor(for: daypart).celestialAnchorY
        return min(1, max(0, (anchor - peak) / (lowest - peak)))
    }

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

/// The parts of a root header the sky has to stay clear of.
nonisolated enum HeaderPart: Hashable, Sendable {
    case frame, words, accessory, controls
}

extension AdaptiveAtmosphere {
    /// The disc for this scene, in the coordinates of its artwork band.
    /// Settings' inset preview has no header above it.
    func celestialRest(layout: ScenicLayout, scene: GeometryProxy) -> CelestialPlacement.Rest {
        let amplitude = celestialAmplitude * placement.idleDriftScale
        return CelestialPlacement.rest(
            sceneSize: CGSize(width: layout.width, height: scene.size.height),
            header: headerSpace(layout: layout, scene: scene.frame(in: .global)),
            daypart: snapshot.phase,
            placement: placement,
            drift: CGSize(width: amplitude, height: amplitude * 0.72)
        )
    }

    private func headerSpace(layout: ScenicLayout, scene: CGRect) -> CelestialPlacement.HeaderSpace? {
        guard inset == false, let parts = clock?.headerFrames[placement],
              let frame = parts[.frame], let controls = parts[.controls], let words = parts[.words] else { return nil }
        // The scene is drawn left to right and mirrored as a whole, so a
        // right-to-left header is measured from the other edge.
        func local(_ rect: CGRect) -> CGRect {
            let x = layoutDirection == .rightToLeft ? scene.maxX - rect.maxX : rect.minX - scene.minX
            return CGRect(x: x - layout.minX, y: rect.minY - scene.minY, width: rect.width, height: rect.height)
        }
        let header = local(frame)
        return .init(
            controls: local(controls),
            wordsMaxX: max(local(words).maxX, parts[.accessory].map { local($0).maxX } ?? 0),
            // The shell pads the header by 8 above and below.
            minY: header.minY - 8,
            contentMinY: header.maxY + 8
        )
    }
}

extension View {
    /// Tells the sky behind a root where part of its header stands.
    func reportsHeader(_ part: HeaderPart, for placement: AtmospherePlacement) -> some View {
        modifier(HeaderPartReporter(part: part, placement: placement))
    }

    /// Reports the header's frame and how far its words reach. The words are
    /// measured on an unseen copy in `AppRootHeader`'s own fonts.
    func reportsHeaderFrame(title: String, context: String?, for placement: AtmospherePlacement) -> some View {
        background(alignment: .topLeading) {
            HeaderWordsProbe(title: title, context: context)
                .reportsHeader(.words, for: placement)
        }
        .reportsHeader(.frame, for: placement)
    }
}

private struct HeaderWordsProbe: View {
    let title: String
    let context: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font((isLarge ? Font.title3 : Font.title2).bold())
                .fontDesign(.rounded)
            if let context {
                Text(context).font(isLarge ? .callout : .subheadline)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .hidden()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct HeaderPartReporter: ViewModifier {
    let part: HeaderPart
    let placement: AtmospherePlacement
    @Environment(\.ambientActivityClock) private var clock

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global).integral
            } action: { frame in
                clock?.setHeader(part, frame: frame, for: placement)
            }
            // Only the accessory comes and goes while its header stays.
            .onDisappear {
                if part == .accessory { clock?.setHeader(part, frame: nil, for: placement) }
            }
    }
}
