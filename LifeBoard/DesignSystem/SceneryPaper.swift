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
        colorScheme == .light && AtmosphereDescriptor.usesInverseHeaderInk(for: phase)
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
