import SwiftUI

/// A compact scenic header for a reading surface. The title is ordinary
/// wrapping text. The valley gets the final 40 points even at the largest size.
public struct ScenicLandscapeHeader: View {
    @State private var readingWidth: CGFloat = 0
    private let kind: ScenicLandscape.Kind
    private let title: String
    private let subtitle: String
    private let paper: Color
    private let isActive: Bool
    @Environment(\.lifeBoardAtmosphereSnapshot) private var snapshot

    public init(_ kind: ScenicLandscape.Kind, title: String, subtitle: String,
                paper: Color = Color.lifeboard(.bgCanvas), isActive: Bool = true) {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.paper = paper
        self.isActive = isActive
    }

    public var body: some View {
        let scene = kind.resolved(for: snapshot.phase)
        VStack(alignment: .leading, spacing: 4) {
            if !subtitle.isEmpty {
                Text(subtitle)
                    .lifeboardFont(.support)
                    .fontWeight(.semibold)
            }
            Text(title)
                .lifeboardFont(.screenTitle)
                .accessibilityAddTraits(.isHeader)
        }
        .foregroundStyle(scene.ink)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded(.up) } action: { readingWidth = $0 }
        .padding(.horizontal, 20)
        .padding(.top, scene.lunar ? 20 : 16)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, minHeight: scene.lunar ? 135 : 116, alignment: .topLeading)
        .background { ScenicLandscape(scene, paper: paper, isActive: isActive, readingWidth: readingWidth + 20) }
        .accessibilityElement(children: .combine)
    }
}

/// Scalable artwork only. The host supplies all labels, actions and playback.
/// The local sky and its ink travel together even if the device changes theme.
public struct ScenicLandscape: View {
    public enum Kind: CaseIterable, Sendable {
        case automatic, dawn, morning, midday, goldenHour, twilight, night

        func resolved(for phase: CelestialPhase) -> Self {
            guard self == .automatic else { return self }
            switch phase {
            case .dawn: return .dawn
            case .morning: return .morning
            case .midday: return .midday
            case .goldenHour: return .goldenHour
            case .twilight: return .twilight
            case .night: return .night
            }
        }

        var lunar: Bool { self == .night || self == .twilight }

        /// For a fixed scene. Use ScenicLandscapeHeader for automatic daypart
        /// changes so the same snapshot sets the colors of the title and sky.
        public var ink: Color {
            Color(lunar ? SemanticColorTokens.foundationOnScenicDark : SemanticColorTokens.foundationOnCelestialAccent)
        }

        func palette(dark: Bool) -> ScenicPalette {
            switch self {
            case .dawn: .dawn
            case .automatic, .morning: .morning
            case .midday: .midday
            case .goldenHour: .goldenHour
            case .twilight: .twilight
            case .night: dark ? .night : .evening
            }
        }
    }

    private let kind: Kind
    private let readingWidth: CGFloat
    private let toolbar: Bool
    private let paper: Color
    private let isActive: Bool
    @Environment(\.lifeBoardAtmosphereSnapshot) private var snapshot
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceTransparency) private var opaque

    public init(_ kind: Kind, paper: Color = Color.lifeboard(.bgCanvas), isActive: Bool = true,
                readingWidth: CGFloat = 170, toolbar: Bool = false) {
        self.kind = kind
        self.readingWidth = readingWidth
        self.toolbar = toolbar
        self.paper = paper
        self.isActive = isActive
    }

    public var body: some View {
        let scene = kind.resolved(for: snapshot.phase)
        let solid = opaque || contrast == .increased || typeSize.isAccessibilitySize
        ScenicForegroundTimeline(active: isActive) { time in
            let drawing = ScenicValley(kind: scene, palette: scene.palette(dark: scheme == .dark),
                                       paper: paper, solid: solid, time: time, readingWidth: readingWidth, toolbar: toolbar)
            Canvas { context, size in
                drawing.paint(&context, size: size)
            }
        }
        .flipsForRightToLeftLayoutDirection(true)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}


/// Home owns the full depth scene. Reading screens have a quieter illustrated horizon.
/// Never run both foreground renderers on the Home root.
struct RootScenicPaper<Depth: View>: View {
    let isRoot: Bool
    let isHome: Bool
    let isActive: Bool
    let snapshot: AtmosphereSnapshot
    @ViewBuilder let depth: () -> Depth
    @Environment(PresentationPreferences.self) private var preferences: PresentationPreferences?
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder var body: some View {
        if isHome && isRoot {
            // AdaptiveAtmosphere selects the live or still rendering tier, and
            // owns the scroll offset, idle clock and Reduce Motion policy.
            depth()
                .overlay(alignment: .topLeading) {
                    let night = AtmosphereDescriptor.usesInverseHeaderInk(for: snapshot.phase)
                    let ground = night ? ScenicPalette.night.zenith : Color.lifeboard(.bgCanvas)
                    let strong = opaque || contrast == .increased
                    LinearGradient(stops: [
                        .init(color: ground.opacity(strong ? 1 : 0.60), location: 0),
                        .init(color: ground.opacity(strong ? 0.94 : 0.34), location: 0.45),
                        .init(color: .clear, location: 0.81)
                    ], startPoint: .leading, endPoint: .trailing)
                    .mask(LinearGradient(stops: [
                        .init(color: .black, location: 0.64),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom))
                    .frame(height: size.isAccessibilitySize ? 304 : 164)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                }
        } else {
            readingSurface
        }
    }

    @ViewBuilder private var readingSurface: some View {
        let scene = ScenicLandscape.Kind.automatic.resolved(for: snapshot.phase)
        let paper = Color.lifeboard(.bgCanvas)
        let solid = opaque || contrast == .increased
        ZStack(alignment: .top) {
            paper
            if !solid && preferences?.renderingTier == .enhanced3D && isRoot {
                depth().opacity(0.075)
                    .mask(LinearGradient(stops: [
                        .init(color: paper.opacity(0), location: 0.20),
                        .init(color: paper, location: 0.56)
                    ], startPoint: .top, endPoint: .bottom))
            }
            ScenicLandscape(scene, paper: paper, isActive: isActive,
                            readingWidth: isRoot ? 118 : 170, toolbar: isRoot)
                .frame(height: isRoot ? (size.isAccessibilitySize ? 228 : 170) : 166)
                .overlay {
                    // Keep the sun visible at the horizon in dark appearance.
                    // A broad fade avoids a rectangular shadow around large titles.
                    if isRoot, scheme == .dark || scene.lunar {
                        let ground = scene.lunar ? ScenicPalette.night.zenith : paper
                        LinearGradient(stops: [
                            .init(color: ground.opacity(0.98), location: 0),
                            .init(color: ground.opacity(0.90), location: 0.44),
                            .init(color: ground.opacity(scene.lunar ? 0.26 : 0.74), location: 0.71),
                            .init(color: ground.opacity(0.06), location: 1)
                        ], startPoint: .leading, endPoint: .trailing)
                        .mask(LinearGradient(stops: [
                            .init(color: ground, location: size.isAccessibilitySize ? 0.86 : 0.77),
                            .init(color: ground.opacity(0), location: 1)
                        ], startPoint: .top, endPoint: .bottom))
                        .flipsForRightToLeftLayoutDirection(true)
                    }
                }
                .opacity(isRoot ? 1 : (solid ? 0 : 0.32))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
