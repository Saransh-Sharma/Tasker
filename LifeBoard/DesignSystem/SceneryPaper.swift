import SwiftUI

/// How much paper lies between the landscape and the reader on every screen
/// below a root: `FeatureScenicCanvas` and `ScreenScaffold` both ask here.
///
/// By day the sky shows through the top. The night plate is dark while light
/// appearance keeps dark ink, so there the paper stays thick from the top edge
/// down and bar titles and headings read wherever they scroll.
enum SceneryPaper {
    /// Enough for secondary ink at 4.5:1 over black, the darkest a plate can be.
    static let nightMinimum = 0.80

    static func isThick(phase: CelestialPhase, colorScheme: ColorScheme) -> Bool {
        // Both mismatches need a floor. A pale noon disc can otherwise
        // shine through the dark editor directly beneath secondary ink.
        (colorScheme == .light) == AtmosphereDescriptor.usesInverseHeaderInk(for: phase)
    }

    static func featureStops(isDark: Bool, isThick: Bool) -> [(opacity: Double, location: Double)] {
        let stops: [(opacity: Double, location: Double)] = [
            (isDark ? 0.24 : 0.12, 0), (isDark ? 0.48 : 0.34, 0.15),
            (0.78, 0.32), (0.96, 0.54), (0.86, 0.83), (0.62, 1)
        ]
        return thickened(stops, when: isThick)
    }

    static func scaffoldStops(mode: ScreenMode, isThick: Bool) -> [(opacity: Double, location: Double)] {
        let paper = mode.canvasOpacity
        let stops: [(opacity: Double, location: Double)] = [
            (paper * 0.28, 0), (paper * 0.66, 0.21), (paper, 0.44), (paper, 0.68),
            (mode == .focused ? 1 : paper * 0.60, 1)
        ]
        return thickened(stops, when: isThick)
    }

    private static func thickened(
        _ stops: [(opacity: Double, location: Double)], when isThick: Bool
    ) -> [(opacity: Double, location: Double)] {
        isThick ? stops.map { (opacity: max($0.opacity, nightMinimum), location: $0.location) } : stops
    }
}

extension EnvironmentValues {
    /// Set by a scaffold that lays paper over the landscape: ink meant for the
    /// bare sky keeps its paper colour there.
    @Entry var sceneryIsUnderPaper = false
}

/// Measure lazy content once. A fully scrolled-out row reserves its measured
/// size, without mounting its controls behind an unrelated toolbar. Its slot
/// remains part of the native scroll view for keyboard and VoiceOver scrolling.
/// The nearest scroll view is important for the nested day canvas.
private struct ScrollPortRow: ViewModifier {
    struct Footprint: Equatable {
        let size: CGSize
        let type: DynamicTypeSize
    }

    let requiresWholeLine: Bool
    @State private var reserved: Footprint?
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        Group {
            if let reserved, reserved.type == typeSize {
                Color.clear.frame(width: reserved.size.width, height: reserved.size.height)
            } else {
                content
            }
        }
        .onGeometryChange(for: Footprint?.self) { [typeSize, requiresWholeLine] proxy in
            guard let port = proxy.bounds(of: .scrollView(axis: .vertical)),
                  port.height > 0, proxy.size.height > 0, proxy.size.width > 0 else { return nil }
            let frame = proxy.frame(in: .scrollView(axis: .vertical))
            // A ruler tick should never read as a different hour because half
            // of its digits slipped under the top edge. Leave controls mounted
            // while any part of their interactive area remains reachable.
            let outside = requiresWholeLine && frame.height <= port.height
                ? frame.minY < 0 || frame.maxY > port.height
                : frame.maxY <= 0 || frame.minY >= port.height
            return outside ? Footprint(size: proxy.size, type: typeSize) : nil
        } action: { footprint in
            reserved = footprint
        }
    }
}

extension View {
    func boundedToScrollPort(requiresWholeLine: Bool = false) -> some View {
        modifier(ScrollPortRow(requiresWholeLine: requiresWholeLine))
    }
}
