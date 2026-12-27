import SwiftUI

extension View {
    /// Reuses the same ambient scene on its owning feature surface.
    /// Apply before the surface material so paint stays behind native content.
    func homeAmbientArtwork(_ kind: DashboardWidgetKind?, enabled: Bool = true, cornerRadius: CGFloat = 24) -> some View {
        background {
            if enabled, let kind {
                HomeCardScene(style: .init(kind: kind, preset: .wide))
                    .clipShape(.rect(cornerRadius: cornerRadius))
            }
        }
    }
}

/// A paper base with a single cached vignette below the reading area.
/// This is background-only, including when the content is empty or scrolling.
struct FeatureScenicCanvas: View {
    let kind: DashboardWidgetKind
    @Environment(\.lifeBoardAtmosphereIsHosted) private var hosted
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.layoutDirection) private var direction
    @State private var loaded: UIImage?
    @State private var loadedKey: String?

    init(_ kind: DashboardWidgetKind) { self.kind = kind }

    private var enabled: Bool { !size.isAccessibilitySize && contrast == .standard && !opaque }
    private var dark: Bool { scheme == .dark }
    private var key: String { "\(kind.rawValue)-\(dark)" }

    var body: some View {
        GrainedCanvas()
            .mask {
                if enabled && hosted {
                    // Reveal the live sky at the toolbar and ease into the
                    // reading plane. Keep the chart and input areas on paper.
                    LinearGradient(stops: [
                        .init(color: .black.opacity(dark ? 0.24 : 0.12), location: 0),
                        .init(color: .black.opacity(dark ? 0.48 : 0.34), location: 0.15),
                        .init(color: .black.opacity(0.78), location: 0.32),
                        .init(color: .black.opacity(0.96), location: 0.54),
                        .init(color: .black.opacity(0.86), location: 0.83),
                        .init(color: .black.opacity(0.62), location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                } else {
                    Rectangle().fill(.black).ignoresSafeArea()
                }
            }
            .ignoresSafeArea()
            .overlay(alignment: .bottomTrailing) {
                if enabled, let loaded, key == loadedKey {
                    GeometryReader { frame in
                        let width = min(frame.size.width * 0.89, frame.size.height * 0.51, 510)
                        // Keep the object contact line above the floating input bar.
                        // Dense metric pages have an illustrated foreground hero.
                        let dense = kind == .bodyMetric || kind == .nutritionSummary
                            || kind == .tasks || kind == .evaConversation || kind == .setupChecklist
                        let lift = min(66, frame.size.height * 0.09)
                        LitArtwork(image: loaded, key: HomeSceneImageCache.shared.key(kind: kind, dark: dark))
                            .frame(width: width, height: width)
                            .clipped()
                            .scaleEffect(x: direction == .rightToLeft ? -1 : 1)
                            .mask {
                                LinearGradient(stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .black.opacity(0.86), location: 0.18),
                                    .init(color: .black, location: 0.51),
                                    .init(color: .black, location: 0.72),
                                    .init(color: .clear, location: 0.96)
                                ], startPoint: .top, endPoint: .bottom)
                            }
                            .mask {
                                LinearGradient(colors: [.clear, .black.opacity(0.88), .black],
                                               startPoint: .leading, endPoint: .trailing)
                            }
                            .saturation(dark ? 1.04 : 1.12)
                            .opacity(dense ? 0.52 : (dark ? 0.86 : 0.98))
                            .offset(y: dense ? 0 : -lift)
                            .frame(width: frame.size.width, height: frame.size.height, alignment: .bottomTrailing)
                    }
                }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .task(id: enabled ? key : "plain") {
                guard enabled else { loaded = nil; loadedKey = nil; return }
                let requested = key
                let image = await HomeSceneImageCache.shared.load(kind: kind, dark: dark, assetName: nil)
                guard !Task.isCancelled else { return }
                loaded = image
                loadedKey = requested
            }
    }
}

/// Dedicated panoramic compositions for feature identity; never persisted as widget kinds.
enum FeatureHeaderScene: String, CaseIterable {
    case home, track, plan, insights, eva, journal, care, routines, goals
    case fasting, body, workout, sleep, movement, nutrition, moment, capture

    var assetName: String { "AmbientSurface_\(rawValue)Header" }

    var fallbackKind: DashboardWidgetKind {
        switch self {
        case .home, .track: .lifeSnapshot
        case .plan: .tasks
        case .insights: .progressReflection
        case .eva: .evaConversation
        case .journal: .journal
        case .care: .care
        case .routines: .routines
        case .goals: .goals
        case .fasting: .fasting
        case .body: .bodyMetric
        case .workout: .workout
        case .sleep: .sleep
        case .movement: .movement
        case .nutrition: .nutritionSummary
        case .moment: .lifeMoment
        case .capture: .quickCapture
        }
    }
}

extension View {
    func featureHeaderArtwork(_ scene: FeatureHeaderScene, enabled: Bool = true, cornerRadius: CGFloat = 24) -> some View {
        background {
            if enabled {
                HomeCardScene(style: .init(kind: scene.fallbackKind, preset: .wide), assetName: scene.assetName)
                    .clipShape(.rect(cornerRadius: cornerRadius))
            }
        }
    }
}
