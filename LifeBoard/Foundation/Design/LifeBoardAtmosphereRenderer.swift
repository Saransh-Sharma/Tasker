import SwiftUI
import UIKit
import Observation

/// The artwork is structurally stable while only its parent position changes.
/// Equatable isolation keeps SwiftUI from rebuilding image decoding, masking,
/// saturation, and brightness work on every atmosphere timeline tick.
private struct AtmosphereScenicPlane: View, Equatable {
    let asset: String
    let layout: AdaptiveAtmosphere.ScenicLayout
    let isDark: Bool

    var body: some View {
        Image(decorative: asset)
            .resizable()
            .scaledToFill()
            .frame(width: layout.width)
            .clipped()
            .saturation(isDark ? 1 : 1.10)
            .brightness(isDark ? -0.065 : 0)
            .id(asset)
            .transition(.opacity)
            .scenicEdges(width: layout.width)
    }
}

private extension View {
    @ViewBuilder func scenicEdges(width: CGFloat) -> some View {
        if width >= 500 {
            mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.16),
                    .init(color: .black, location: 0.84),
                    .init(color: .clear, location: 1)
                ], startPoint: .leading, endPoint: .trailing)
            }
        } else {
            self
        }
    }
}

/// The accessibility/color wash belongs between stars and the celestial but
/// has no time input. Keeping it equatable preserves that exact z-order while
/// preventing the shared clock from rebuilding its gradients every frame.
private struct AtmospherePhaseWash: View, Equatable {
    let usesInverseHeaderInk: Bool
    let scrimStrength: Double
    let usesIncreasedContrast: Bool
    let isDark: Bool
    let reduceTransparency: Bool

    var body: some View {
        let contrastBoost = usesIncreasedContrast ? 0.12 : 0
        let darkBoost = isDark ? 0.20 : 0
        LinearGradient(
            colors: usesInverseHeaderInk
                ? [Color.black.opacity(scrimStrength + contrastBoost), Color.clear, Color(SemanticColorTokens.foundationCanvas).opacity(0.07 + darkBoost * 0.65)]
                : [Color(SemanticColorTokens.foundationSurfaceSolid).opacity(scrimStrength + contrastBoost), Color.clear, Color(SemanticColorTokens.foundationCanvas).opacity(darkBoost)],
            startPoint: .top,
            endPoint: .bottom
        )
        .opacity(reduceTransparency ? 1 : 0.94)
    }
}

public struct AmbientRenderingPolicy: Equatable, Sendable {
    public let requestedTier: AmbientRenderingTier
    public let effectiveTier: AmbientRenderingTier
    public let maximumParallax: CGFloat
    public let transitionDuration: TimeInterval
    public let allowsIdleMotion: Bool

    public static func resolve(
        requestedTier: AmbientRenderingTier,
        comfortProfile: ComfortProfile,
        reduceMotion: Bool,
        lowPowerMode: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled,
        thermalState: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState
    ) -> AmbientRenderingPolicy {
        // Applied here rather than trusted to the caller. This parameter was a
        // raw `Bool` that happened to be correct only because its single call
        // site pre-applied the override; any second caller passing
        // `@Environment(\.accessibilityReduceMotion)` straight through would
        // have silently pinned the ambient tier to `.static` with Full Motion
        // on. Resolving inside makes that impossible rather than merely
        // discouraged. `MotionOverride.resolve` is idempotent, so a caller that
        // already resolved loses nothing.
        let reduceMotion = MotionOverride.resolve(reduceMotion)
        let constrained = reduceMotion || lowPowerMode || thermalState == .serious || thermalState == .critical
        let effectiveTier: AmbientRenderingTier
        if reduceMotion {
            effectiveTier = .static
        } else if constrained, requestedTier == .enhanced3D {
            effectiveTier = .ambient2D
        } else {
            effectiveTier = requestedTier
        }

        var maximumParallax: CGFloat
        let transitionDuration: TimeInterval
        let allowsIdleMotion: Bool
        switch comfortProfile {
        case .calm:
            maximumParallax = 0
            transitionDuration = 0.18
            allowsIdleMotion = false
        case .balanced:
            maximumParallax = constrained ? 0 : 18
            transitionDuration = 0.24
            allowsIdleMotion = !reduceMotion && thermalState != .critical && thermalState != .serious
        case .playful:
            maximumParallax = constrained ? 0 : 30
            transitionDuration = 0.28
            allowsIdleMotion = !reduceMotion && thermalState != .critical && thermalState != .serious
        }

        // The rendering tier is what finally decides how much depth the scene
        // has. Before this, `effectiveTier` was computed and then read by
        // nothing at all, so the user-facing "Visual detail" control — Still /
        // Atmosphere / Depth — changed precisely nothing.
        switch effectiveTier {
        case .static:
            maximumParallax = 0
        case .ambient2D:
            break
        case .enhanced3D:
            maximumParallax *= 1.8
        }

        return AmbientRenderingPolicy(
            requestedTier: requestedTier,
            effectiveTier: effectiveTier,
            maximumParallax: maximumParallax,
            transitionDuration: transitionDuration,
            allowsIdleMotion: allowsIdleMotion && effectiveTier != .static
        )
    }
}

// MARK: - Time-driven celestial atmosphere

public enum CelestialPhase: String, Codable, CaseIterable, Hashable, Sendable {
    case dawn
    case morning
    case midday
    case goldenHour
    case twilight
    case night

    public static func resolve(at date: Date = Date(), calendar: Calendar = .current) -> Self {
        switch calendar.component(.hour, from: date) {
        case 5..<8: .dawn
        case 8..<12: .morning
        case 12..<17: .midday
        case 17..<19: .goldenHour
        case 19..<21: .twilight
        default: .night
        }
    }

    public var semanticDaypart: ResolvedDaypart {
        switch self {
        case .dawn, .morning: .morning
        case .midday: .afternoon
        case .goldenHour, .twilight: .evening
        case .night: .night
        }
    }

    public static func manualPhase(for selection: DaypartSelection) -> Self? {
        switch selection {
        case .automatic: nil
        case .morning: .morning
        case .afternoon: .midday
        case .evening: .goldenHour
        case .night: .night
        }
    }

    public static func nextBoundary(after date: Date, calendar: Calendar = .current) -> Date {
        let phase = resolve(at: date, calendar: calendar)
        let start = calendar.startOfDay(for: date)
        let targetHour: Int
        let dayOffset: Int
        switch phase {
        case .dawn: (targetHour, dayOffset) = (8, 0)
        case .morning: (targetHour, dayOffset) = (12, 0)
        case .midday: (targetHour, dayOffset) = (17, 0)
        case .goldenHour: (targetHour, dayOffset) = (19, 0)
        case .twilight: (targetHour, dayOffset) = (21, 0)
        case .night:
            if calendar.component(.hour, from: date) < 5 {
                (targetHour, dayOffset) = (5, 0)
            } else {
                (targetHour, dayOffset) = (5, 1)
            }
        }
        let targetDay = calendar.date(byAdding: .day, value: dayOffset, to: start) ?? start
        return calendar.date(bySettingHour: targetHour, minute: 0, second: 0, of: targetDay)
            ?? date.addingTimeInterval(60)
    }
}

public struct AtmosphereDescriptor: Equatable, Sendable {
    public let phase: CelestialPhase
    public let backgroundAsset: String
    public let celestialAsset: String
    public let fallbackHex: String
    public let usesInverseHeaderInk: Bool
    public let scrimStrength: Double
    public let celestialAnchorX: Double
    public let celestialAnchorY: Double
    public let celestialScale: Double
    public let compactStarCount: Int
    public let regularStarCount: Int

    /// Whether content resting directly on this phase's scene needs light ink.
    /// Exposed on the phase so headers and overlays can ask without building a
    /// whole descriptor, and so there is one answer rather than each surface
    /// re-deciding with its own `phase == .night` check.
    public static func usesInverseHeaderInk(for phase: CelestialPhase) -> Bool {
        descriptor(for: phase).usesInverseHeaderInk
    }

    /// The Night plate stays dark down to the lake. The previous painted
    /// sky faded into light paper at 290 pt and needed a position cutoff.
    public static func needsInverseInk(for phase: CelestialPhase, atGlobalMinY _: CGFloat) -> Bool {
        usesInverseHeaderInk(for: phase)
    }

    /// Celestial anchors deliberately sit in the trailing-top corner across
    /// every phase. Morning previously anchored at x 0.52 with the largest
    /// scale in the set, which put a full-strength sun directly behind the
    /// greeting and the date line. Keeping the celestial off the leading
    /// reading column preserves the calm negative-space field the design
    /// contract asks for, and lets each phase differ by mood rather than by
    /// how much text it obscures.
    public static func descriptor(for phase: CelestialPhase) -> Self {
        switch phase {
        case .dawn:
            .init(phase: phase, backgroundAsset: "CelestialDawnBackground", celestialAsset: "CelestialDawn", fallbackHex: SceneHex.dawnFallback, usesInverseHeaderInk: false, scrimStrength: 0.10, celestialAnchorX: 0.73, celestialAnchorY: 0.15, celestialScale: 0.52, compactStarCount: 0, regularStarCount: 0)
        case .morning:
            .init(phase: phase, backgroundAsset: "CelestialMorningBackground", celestialAsset: "CelestialMorning", fallbackHex: SceneHex.morningFallback, usesInverseHeaderInk: false, scrimStrength: 0.08, celestialAnchorX: 0.73, celestialAnchorY: 0.13, celestialScale: 0.54, compactStarCount: 0, regularStarCount: 0)
        case .midday:
            .init(phase: phase, backgroundAsset: "CelestialMiddayBackground", celestialAsset: "CelestialMidday", fallbackHex: SceneHex.middayFallback, usesInverseHeaderInk: false, scrimStrength: 0.12, celestialAnchorX: 0.73, celestialAnchorY: 0.11, celestialScale: 0.50, compactStarCount: 0, regularStarCount: 0)
        case .goldenHour:
            .init(phase: phase, backgroundAsset: "CelestialGoldenHourBackground", celestialAsset: "CelestialGoldenHour", fallbackHex: SceneHex.goldenHourFallback, usesInverseHeaderInk: false, scrimStrength: 0.13, celestialAnchorX: 0.73, celestialAnchorY: 0.17, celestialScale: 0.52, compactStarCount: 0, regularStarCount: 0)
        case .twilight:
            .init(phase: phase, backgroundAsset: "CelestialTwilightBackground", celestialAsset: "CelestialTwilight", fallbackHex: SceneHex.twilightFallback, usesInverseHeaderInk: false, scrimStrength: 0.20, celestialAnchorX: 0.73, celestialAnchorY: 0.15, celestialScale: 0.48, compactStarCount: 8, regularStarCount: 12)
        case .night:
            .init(phase: phase, backgroundAsset: "CelestialNightBackground", celestialAsset: "CelestialNight", fallbackHex: SceneHex.nightFallback, usesInverseHeaderInk: true, scrimStrength: 0.30, celestialAnchorX: 0.73, celestialAnchorY: 0.14, celestialScale: 0.46, compactStarCount: 14, regularStarCount: 22)
        }
    }
}

public struct AtmosphereSnapshot: Equatable, Sendable {
    public let phase: CelestialPhase
    public let semanticDaypart: ResolvedDaypart
    public let observedAt: Date
    public let nextBoundary: Date
    public let transitionIdentity: String

    public init(
        phase: CelestialPhase,
        observedAt: Date,
        nextBoundary: Date,
        transitionIdentity: String? = nil
    ) {
        self.phase = phase
        semanticDaypart = phase.semanticDaypart
        self.observedAt = observedAt
        self.nextBoundary = nextBoundary
        self.transitionIdentity = transitionIdentity ?? "\(phase.rawValue)-\(Int(nextBoundary.timeIntervalSince1970))"
    }

    public static func resolve(at date: Date = Date(), calendar: Calendar = .current) -> Self {
        let phase = CelestialPhase.resolve(at: date, calendar: calendar)
        return .init(
            phase: phase,
            observedAt: date,
            nextBoundary: CelestialPhase.nextBoundary(after: date, calendar: calendar)
        )
    }

    public func replacingPhase(_ phase: CelestialPhase) -> Self {
        .init(
            phase: phase,
            observedAt: observedAt,
            nextBoundary: nextBoundary,
            transitionIdentity: "manual-\(phase.rawValue)-\(Int(nextBoundary.timeIntervalSince1970))"
        )
    }
}

@MainActor
@Observable
public final class AtmosphereClock {
    public private(set) var snapshot: AtmosphereSnapshot
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let calendar: @Sendable () -> Calendar

    public init(
        now: @escaping @Sendable () -> Date = { Date() },
        calendar: @escaping @Sendable () -> Calendar = { Calendar.current }
    ) {
        self.now = now
        self.calendar = calendar
        let current = now()
        snapshot = .resolve(at: current, calendar: calendar())
    }

    public func refresh() {
        let current = now()
        snapshot = .resolve(at: current, calendar: calendar())
    }

    public func run() async {
        while Task.isCancelled == false {
            refresh()
            let delay = max(1, snapshot.nextBoundary.timeIntervalSince(now()) + 0.05)
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
        }
    }
}

private struct AtmosphereSnapshotKey: EnvironmentKey {
    static let defaultValue = AtmosphereSnapshot.resolve()
}

private struct AtmosphereHostedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var lifeBoardAtmosphereSnapshot: AtmosphereSnapshot {
        get { self[AtmosphereSnapshotKey.self] }
        set { self[AtmosphereSnapshotKey.self] = newValue }
    }

    var lifeBoardAtmosphereIsHosted: Bool {
        get { self[AtmosphereHostedKey.self] }
        set { self[AtmosphereHostedKey.self] = newValue }
    }
}

/// Only for ink drawn directly on the landscape. Text on paper cards
/// continues to use its own appearance. No scroll-position observer is needed.
struct NightSkyAwareForeground: ViewModifier {
    let base: Color
    let inverse: Color
    @Environment(\.lifeBoardAtmosphereSnapshot) private var snapshot
    @Environment(\.sceneryIsUnderPaper) private var isUnderPaper

    func body(content: Content) -> some View {
        let darkScene = isUnderPaper == false && AtmosphereDescriptor.usesInverseHeaderInk(for: snapshot.phase)
        content
            .foregroundStyle(isUnderPaper ? base : (darkScene ? inverse : Color(SemanticColorTokens.inkPrimary)))
            .background { if !isUnderPaper { ScenicReadingLight(inverse: darkScene) } }
    }
}

extension View {
    func nightSkyAwareForeground(
        _ base: Color,
        inverse: Color = Color(SemanticColorTokens.foundationOnScenicDark)
    ) -> some View {
        modifier(NightSkyAwareForeground(base: base, inverse: inverse))
    }
}

public struct AtmosphereHost<Content: View>: View {
    private let preferences: PresentationPreferences
    private let placement: AtmospherePlacement
    private let content: Content
    @State private var clock: AtmosphereClock

    public init(
        preferences: PresentationPreferences,
        placement: AtmospherePlacement,
        clock: AtmosphereClock? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.preferences = preferences
        self.placement = placement
        self.content = content()
        _clock = State(initialValue: clock ?? AtmosphereClock())
    }

    public var body: some View {
        let snapshot = effectiveSnapshot
        content
            .overlay(alignment: .topLeading) {
            if ProcessInfo.processInfo.arguments.contains("-UI_TESTING") {
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityLabel("Celestial atmosphere: \(snapshot.phase.rawValue)")
                    .accessibilityIdentifier("lifeboard.atmosphere.\(snapshot.phase.rawValue)")
            }
            }
        .environment(\.lifeBoardAtmosphereSnapshot, snapshot)
        .environment(\.lifeBoardAtmosphereIsHosted, true)
        .task {
            // Decode the 6.29 MB daypart bitmaps off the main thread before the
            // first draw asks for them, so the flat scene colour underneath is
            // never what the user sees while a cold decode finishes.
            CelestialAssetPreheater.preheat(around: snapshot.phase)
            await clock.run()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in clock.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name.NSSystemTimeZoneDidChange)) { _ in clock.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in clock.refresh() }
    }

    private var effectiveSnapshot: AtmosphereSnapshot {
        if let fixture = CelestialPhaseFixture.active {
            return clock.snapshot.replacingPhase(fixture.phase)
        }
        _ = preferences.resolvedDaypart(at: clock.snapshot.observedAt)
        guard let manual = CelestialPhase.manualPhase(for: preferences.daypartSelection) else {
            return clock.snapshot
        }
        return clock.snapshot.replacingPhase(manual)
    }
}

public struct AdaptiveAtmosphere: View {
    public let snapshot: AtmosphereSnapshot
    public let placement: AtmospherePlacement
    public let requestedTier: AmbientRenderingTier
    public let comfortProfile: ComfortProfile
    public let showsCelestial: Bool

    // Internal rather than private: the motion budget lives in
    // `AdaptiveAtmosphereMotion.swift` so this view type stays under the
    // file-size ratchet's per-type ceiling, and an extension in another file
    // cannot see `private` members.
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.colorSchemeContrast) private var accessibilityContrast
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) var scenePhase
    @Environment(\.lifeBoardComposerScrollObserver) var scrollObserver
    @Environment(\.lifeBoardRootActivity) private var rootActivity
    @State private var transitionTrigger = 0
    @State private var orbit = ScenicOrbit()
    @Environment(\.scenicInset) var inset
    @Environment(\.layoutDirection) var layoutDirection
    @Environment(\.ambientActivityClock) var clock
    @State private var isVisuallyPresent = true
    @State var powerRevision = 0
    @State var editing = false
    @Environment(PresentationPreferences.self) var preferences: PresentationPreferences?
    public init(
        snapshot: AtmosphereSnapshot,
        placement: AtmospherePlacement = .home,
        requestedTier: AmbientRenderingTier = .ambient2D,
        comfortProfile: ComfortProfile = .balanced,
        showsCelestial: Bool = true
    ) {
        self.snapshot = snapshot
        self.placement = placement
        self.requestedTier = requestedTier
        self.comfortProfile = comfortProfile
        self.showsCelestial = showsCelestial
    }
    public var body: some View {
        let descriptor = AtmosphereDescriptor.descriptor(for: snapshot.phase)
        GeometryReader { proxy in
            let layout = scenicLayout(for: proxy.size)
            let rest = celestialRest(layout: layout, scene: proxy)
            ZStack {
                Color(lifeboardHex: descriptor.fallbackHex)
                    .id(descriptor.backgroundAsset)
                    .transition(.opacity)

                // At regular width the crisp artwork stays capped at a portrait
                // band so it is never stretched. On its own that left a hard
                // vertical seam against the flat canvas — a bright stripe down
                // the middle of iPad. A full-bleed, heavily blurred copy of the
                // same art sits underneath so the band's edges dissolve into
                // colour that belongs to the scene.
                if layout.width < proxy.size.width - 1 {
                    scenicBed(descriptor: descriptor)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }

                // One clock owns every continuously moving atmosphere leaf.
                // The raw scroll offset is observation-ignored and sampled by
                // this clock, so scrolling no longer invalidates this parent or
                // the shell's static backdrop hierarchy on every point.
                // The nocturnal veil is drawn inside the motion layers, under the
                // celestial body: laid over everything, its navy wash turned the
                // sun a muddy olive in dark appearance.
                motionLayers(descriptor: descriptor, layout: layout, size: proxy.size, rest: rest)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .sceneTide(enabled: ambientPolicy.allowsIdleMotion && requestedTier != .enhanced3D,
                center: UnitPoint(x: (rest.centre.x + layout.minX) / max(1, proxy.size.width), y: rest.centre.y / max(1, proxy.size.height)),
                trigger: transitionTrigger,
                daypart: snapshot.semanticDaypart
            )
            // Keep the moon and its lake reflection together, opposite the
            // reading edge of the header in both writing directions.
            .flipsForRightToLeftLayoutDirection(true)
        }
        .animation(
            ambientPolicy.allowsIdleMotion ? InteractionMotion.dayShift(reduceMotion: reduceMotion) : nil,
            value: snapshot.transitionIdentity
        )
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onChange(of: snapshot.transitionIdentity) { _, _ in transitionTrigger &+= 1 }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in editing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in editing = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in powerRevision &+= 1 }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in powerRevision &+= 1 }
    }
}

extension AdaptiveAtmosphere {
    /// Wide-layout underlay: the same daypart art, blown out and blurred until
    /// it reads as ambient colour rather than a second picture.
    private func scenicBed(descriptor: AtmosphereDescriptor) -> some View {
        let preblurredAsset = descriptor.backgroundAsset.replacingOccurrences(
            of: "Background",
            with: "Bed"
        )
        return Image(decorative: preblurredAsset)
            .resizable()
            .scaledToFill()
            .saturation(colorScheme == .dark ? 0.83 : 0.92)
            .brightness(colorScheme == .dark ? -0.16 : -0.02)
            .overlay(Color(lifeboardHex: descriptor.fallbackHex).opacity(0.42))
            .id(preblurredAsset)
            .transition(.opacity)
    }

    private func scenicPlane(descriptor: AtmosphereDescriptor, layout: ScenicLayout) -> some View {
        AtmosphereScenicPlane(
            asset: descriptor.backgroundAsset,
            layout: layout,
            isDark: colorScheme == .dark
        )
        .equatable()
    }

    /// The upper plane comes from the approved Folio art. Keep the existing
    /// orbit, motion budget and water pass visible through its lower edge.
    @ViewBuilder private func folioHorizon(size:CGSize) -> some View {
        if !reduceTransparency && accessibilityContrast != .increased && !inset {
            let strength: Double = placement.suppressesAmbientDetail ? 0.26 : 0.90
            let height = min(max(size.height*0.54, size.width*0.56),size.height*0.82)
            FolioHorizon(phase:snapshot.phase)
                .frame(width:size.width,height:height)
                .mask(LinearGradient(stops:[
                    .init(color:.black,location:0),.init(color:.black,location:0.59),
                    .init(color:.black.opacity(0.8),location:0.75),.init(color:.clear,location:1)
                ],startPoint:.top,endPoint:.bottom))
                .opacity(strength)
                .frame(width:size.width,height:size.height,alignment:.top)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func phaseWash(descriptor: AtmosphereDescriptor) -> some View {
        AtmospherePhaseWash(
            usesInverseHeaderInk: descriptor.usesInverseHeaderInk,
            scrimStrength: descriptor.scrimStrength,
            usesIncreasedContrast: accessibilityContrast == .increased,
            isDark: colorScheme == .dark,
            reduceTransparency: reduceTransparency
        )
        .equatable()
    }

    /// The date, root title and status bar share the top of the sky. Hold
    /// the veil through that band. The celestial body is drawn above it.
    @ViewBuilder
    private func nocturnalVeil() -> some View {
        if colorScheme == .dark {
            let canvas = Color(
                lifeboardHex: DaypartTokens
                    .darkPalette(for: snapshot.semanticDaypart)
                    .canvas
            )
            LinearGradient(
                stops: [
                    .init(color: canvas.opacity(snapshot.phase == .night ? 0.26 : 0.68), location: 0),
                    .init(color: canvas.opacity(snapshot.phase == .night ? 0.38 : 0.68), location: 0.16),
                    .init(color: canvas.opacity(snapshot.phase == .night ? 0.46 : 0.54), location: 0.28),
                    .init(color: canvas.opacity(snapshot.phase == .night ? 0.32 : 0.55), location: 0.55),
                    .init(color: canvas.opacity(snapshot.phase == .night ? 0.46 : 0.67), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }
}

extension AdaptiveAtmosphere {
    @ViewBuilder
    private func motionLayers(
        descriptor: AtmosphereDescriptor,
        layout: ScenicLayout,
        size: CGSize,
        rest: CelestialPlacement.Rest
    ) -> some View {
        let policy = ambientPolicy
        let active = isVisuallyPresent && scenePhase == .active && rootActivity.performsContinuousWork
            && (clock?.isCovered != true || placement == .onboarding)
        let moving = active && policy.allowsIdleMotion && placement.allowsIdleDrift && clock?.hasForeground != true
        let paused = HomeReferenceClock.freezesArtwork || !moving
        let streaming = clock?.streaming == true
        let quiet = streaming || editing || ProcessInfo.processInfo.isLowPowerModeEnabled
        let rate: Double = quiet ? 10 : (clock?.isIdle == true || placement.suppressesAmbientDetail ? 20 : 30)
        let live = !paused && policy.effectiveTier == .enhanced3D && !quiet
            && !ProcessInfo.processInfo.arguments.contains("-LIFEBOARD_DISABLE_SCENE_GPU")
        let lunar = descriptor.phase == .night || descriptor.phase == .twilight
        let amplitude = celestialAmplitude * placement.idleDriftScale * (quiet ? 0.3 : 1)
        Group {
            if live {
                let count = size.width >= 700 ? descriptor.regularStarCount : descriptor.compactStarCount
                let stars = placement.suppressesAmbientDetail || count == 0 ? 0 :
                    (reduceTransparency ? max(4, count / 2) : count)
                let stage = ScenicStage(
                    descriptor: descriptor, placement: placement, clock: clock,
                    rest: rest.centre, diameter: rest.radius * 2, scroll: scrollObserver, travel: policy.maximumParallax, amplitude: amplitude,
                    dark: colorScheme == .dark, lunar: lunar, stars: stars, solid: reduceTransparency,
                    paused: paused, idle: clock?.isIdle == true || placement.suppressesAmbientDetail,
                    orbit: orbit
                )
                ZStack {
                    scenicPlane(descriptor: descriptor, layout: layout)
                        .frame(width: layout.width, height: size.height)
                    stage
                        .frame(width: layout.width, height: size.height)
                        .id(descriptor.backgroundAsset)
                    folioHorizon(size: size)
                    atmosphericWash(descriptor)
                    if showsCelestial {
                        ScenicOrb(orbit: orbit, descriptor: descriptor, diameter: rest.diameter,
                                  opacity: celestialOpacity, lunar: lunar)
                            .frame(width: layout.width, height: size.height)
                    }
                }
            } else {
                // The non-Metal fallback retains the same artwork, accessibility
                // and low-power behaviour, including its reduced update rate.
                compositeLayers(descriptor: descriptor, layout: layout, size: size, rest: rest, rate: rate,
                                paused: paused, active: active, quiet: quiet, lunar: lunar, amplitude: amplitude)
            }
        }
        #if DEBUG
        .onChange(of: active ? "\(descriptor.backgroundAsset) \(placement.rawValue) \(policy.effectiveTier.rawValue) \(live ? "metal" : "composite")" : nil,
                  initial: true) { _, detail in
            if let detail { DepthPreview.record(.rendering, detail, inset: inset) }
        }
        #endif
        .modifier(VisualTimelineRegistration(isActive: !paused))
        .onScrollVisibilityChange(threshold: 0.001) { isVisuallyPresent = $0 }
        .onAppear { isVisuallyPresent = true }
        .onDisappear { isVisuallyPresent = false }
    }

    @ViewBuilder
    private func atmosphericWash(_ descriptor: AtmosphereDescriptor) -> some View {
        phaseWash(descriptor: descriptor)

        if colorScheme == .light && !descriptor.usesInverseHeaderInk {
            let paper = Color(SemanticColorTokens.foundationCanvas)
            LinearGradient(stops: [
                .init(color: .clear, location: 0.16),
                .init(color: paper.opacity(0.13), location: 0.35),
                .init(color: paper.opacity(0.25), location: 0.60),
                .init(color: paper.opacity(0.35), location: 1)
            ], startPoint: .top, endPoint: .bottom)
            // Keep the leading label column clear of the darkest trees.
            LinearGradient(stops: [
                .init(color: paper.opacity(0.49), location: 0),
                .init(color: paper.opacity(0.35), location: 0.24),
                .init(color: .clear, location: 0.60)
            ], startPoint: .leading, endPoint: .trailing)
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0.18),
                    .init(color: .black, location: 0.38),
                    .init(color: .black, location: 0.56),
                    .init(color: .clear, location: 0.75)
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        nocturnalVeil()
    }
}

extension AdaptiveAtmosphere {
    private func compositeLayers(descriptor: AtmosphereDescriptor, layout: ScenicLayout,
                                 size: CGSize, rest: CelestialPlacement.Rest, rate: Double, paused: Bool, active: Bool,
                                 quiet: Bool, lunar: Bool, amplitude: CGFloat) -> some View {
        return TimelineView(.animation(minimumInterval: 1 / rate, paused: paused)) { _ in
            let time = paused
                ? 0.0 : (clock?.time ?? CACurrentMediaTime())
            let parallax = quiet || paused ? 0 : min(sampledParallaxOffset, size.height * 0.02)
            let drift = ScenicMotion.discOffset(time: time, amplitude: amplitude, diameter: rest.radius * 2, travel: parallax)
            let x = rest.centre.x + drift.x
            let y = rest.centre.y + drift.y
            let centre = CGPoint(x: x + layout.minX, y: y)
            let cover = SkyLight.cover(time)
            ZStack {
                scenicPlane(descriptor: descriptor, layout: layout)
                    .frame(width: layout.width, height: size.height)
                    .overlay {
                        LinearGradient(colors: [.clear, .indigo.opacity(0.13 * cover), .clear],
                                       startPoint: .top, endPoint: .bottom)
                            .scenicEdges(width: layout.width)
                    }
                    .position(x: layout.midX, y: size.height / 2 - parallax * 0.35)

                folioHorizon(size:size).offset(y:-parallax*0.12)
                if !quiet && !placement.suppressesAmbientDetail {
                    ScenicReflections(time: time, discX: x, lunar: lunar, translation: -parallax * 0.35)
                        .frame(width: layout.width, height: size.height)
                        .scenicEdges(width: layout.width)
                }
                SkyDetails(time: time, lunar: lunar, birds: !quiet && !placement.suppressesAmbientDetail)
                    .frame(width: layout.width, height: size.height * 0.24)
                    .scenicEdges(width: layout.width)
                    .position(x: layout.midX, y: size.height * 0.12)
                    .onChange(of: Int(time * (quiet ? 1 : 2)), initial: true) { _, _ in
                        if active && !paused { clock?.updateLight(cover) }
                    }

                if !quiet, descriptor.compactStarCount > 0,
                   placement.suppressesAmbientDetail == false {
                    starField(
                        descriptor: descriptor,
                        layout: layout,
                        size: size,
                        time: time,
                        paused: paused
                    )
                }

                atmosphericWash(descriptor)
                if showsCelestial {
                    celestial(descriptor: descriptor, diameter: rest.diameter, position: centre, cover: cover)
                }
            }
        }
    }

    /// The celestial is decoration. At accessibility text sizes the header
    /// copy runs the full width and crossed the disc — light title ink on the
    /// gold sun — so it steps back to a faint disc there.
    private var celestialOpacity: Double {
        if dynamicTypeSize.isAccessibilitySize { return 0.28 }
        if reduceTransparency { return 0.94 }
        return colorScheme == .dark ? 0.84 : 1
    }

    private func celestial(
        descriptor: AtmosphereDescriptor,
        diameter: CGFloat,
        position: CGPoint,
        cover: Double
    ) -> some View {
        Image(decorative: descriptor.celestialAsset)
            .resizable()
            .scaledToFit()
            .frame(width: diameter, height: diameter)
            // Above the veil now, so dark appearance softens the body by
            // opacity — hue intact — instead of tinting it toward the canvas.
            .background {
                let lunar = descriptor.phase == .night || descriptor.phase == .twilight
                let halo = SkyDetails.halo(lunar: lunar)
                RadialGradient(stops: [
                    .init(color: .white.opacity(lunar ? 0.36 : 0.88), location: 0),
                    .init(color: halo.opacity((lunar ? 0.24 : 0.42) * (1 - cover * 0.6)), location: 0.24),
                    .init(color: halo.opacity(lunar ? 0.06 : 0.10), location: 0.62),
                    .init(color: halo.opacity(0), location: 1)
                ], center: .center, startRadius: diameter * 0.25, endRadius: diameter * 0.5)
            }
            .opacity(celestialOpacity * (1 - cover * 0.14))
            .position(position)
            .id(descriptor.celestialAsset)
            .transition(.opacity.combined(with: .scale(scale: 0.992)))
    }
}

public struct AtmosphereView: View {
    public let daypart: ResolvedDaypart
    public let requestedTier: AmbientRenderingTier
    public let comfortProfile: ComfortProfile

    @Environment(\.lifeBoardAtmosphereSnapshot) private var sharedSnapshot
    @Environment(\.lifeBoardAtmosphereIsHosted) private var isHosted

    public init(
        daypart: ResolvedDaypart,
        requestedTier: AmbientRenderingTier = .ambient2D,
        comfortProfile: ComfortProfile = .balanced
    ) {
        self.daypart = daypart
        self.requestedTier = requestedTier
        self.comfortProfile = comfortProfile
    }

    public var body: some View {
        Group {
            if isHosted {
                Color.clear
            } else {
                AdaptiveAtmosphere(
                    snapshot: compatibleSnapshot,
                    placement: .track,
                    requestedTier: requestedTier,
                    comfortProfile: comfortProfile
                )
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var compatibleSnapshot: AtmosphereSnapshot {
        if sharedSnapshot.semanticDaypart == daypart { return sharedSnapshot }
        let phase: CelestialPhase
        switch daypart {
        case .morning: phase = .morning
        case .afternoon: phase = .midday
        case .evening: phase = .goldenHour
        case .night: phase = .night
        }
        return sharedSnapshot.replacingPhase(phase)
    }
}

// MARK: - Scenic paper backdrops

/// The user-supplied paper artwork is intentionally kept separate from the
/// transparent celestial assets. This lets daypart motion move one small
/// decorative layer while the readable canvas remains perfectly stable.
public struct ScenicBackdrop: View {
    public enum Scene: String, CaseIterable, Sendable {
        case home
        case plan
        case secondary
    }

    public let scene: Scene
    public let daypart: ResolvedDaypart
    public let requestedTier: AmbientRenderingTier
    public let comfortProfile: ComfortProfile
    public let showsSun: Bool

    @Environment(\.lifeBoardAtmosphereSnapshot) private var sharedSnapshot
    @Environment(\.lifeBoardAtmosphereIsHosted) private var isHosted

    public init(
        scene: Scene,
        daypart: ResolvedDaypart,
        requestedTier: AmbientRenderingTier = .ambient2D,
        comfortProfile: ComfortProfile = .balanced,
        showsSun: Bool = true
    ) {
        self.scene = scene
        self.daypart = daypart
        self.requestedTier = requestedTier
        self.comfortProfile = comfortProfile
        self.showsSun = showsSun
    }

    public var body: some View {
        Group {
            if isHosted {
                Color.clear
            } else {
                AdaptiveAtmosphere(
                    snapshot: compatibleSnapshot,
                    placement: placement,
                    requestedTier: requestedTier,
                    comfortProfile: comfortProfile,
                    showsCelestial: showsSun
                )
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var placement: AtmospherePlacement {
        switch scene {
        case .home: .home
        case .plan: .plan
        case .secondary: .insights
        }
    }

    private var compatibleSnapshot: AtmosphereSnapshot {
        if sharedSnapshot.semanticDaypart == daypart { return sharedSnapshot }
        let phase: CelestialPhase
        switch daypart {
        case .morning: phase = .morning
        case .afternoon: phase = .midday
        case .evening: phase = .goldenHour
        case .night: phase = .night
        }
        return sharedSnapshot.replacingPhase(phase)
    }
}

// MARK: - Shared premium content primitives

/// Opaque reading surface for information. Glass is intentionally excluded
/// from this component so text, charts, forms, and lists remain quiet.
public struct PaperSection<Content: View>: View {
    private let content: Content
    private let cornerRadius: CGFloat
    private let padding: CGFloat

    public init(
        cornerRadius: CGFloat = Radius.card,
        padding: CGFloat = 16,
        @ViewBuilder content: () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            // Was a hand-drawn fill plus a stroke — a tenth way to draw a card,
            // and the one behind every `StatusSurface` in the app, so all 56
            // state surfaces rendered as flat rectangles rather than clay.
            // Through the primitive they get the lit edge, the contact shade and
            // the Reduce Transparency and Increase Contrast handling, which is
            // where the `contrast` branch this used to do by hand now lives.
            .lifeBoardClaySurface(.raised, cornerRadius: cornerRadius)
    }
}

public struct TactileTile<Label: View>: View {
    private let action: () -> Void
    private let accessibilityLabel: String
    private let label: Label

    public init(
        accessibilityLabel: String,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.accessibilityLabel = accessibilityLabel
        self.action = action
        self.label = label()
    }

    public var body: some View {
        Button {
            Haptic.pick.play()
            action()
        } label: {
            label
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileTileButtonStyle())
        .accessibilityLabel(accessibilityLabel)
    }
}

public struct TactileTileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(12)
            // Was a hand-drawn fill plus a stroke — the same flat rectangle the
            // clay primitive exists to stop anyone drawing again. Going through
            // the primitive gets it the specular rim, the contact shade that
            // deepens under the finger, and the Reduce Transparency fallback.
            .lifeBoardClaySurface(
                .raised,
                cornerRadius: Radius.card,
                isPressed: configuration.isPressed
            )
            .scaleEffect(configuration.isPressed && reduceMotion == false ? 0.97 : 1)
            .brightness(configuration.isPressed ? -0.025 : 0)
            .animation(MotionProfile.press.animation(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

public enum VisualFixtureRoot: String, CaseIterable, Sendable {
    case home
    case plan
    case track
    case insights
    case eva
}

public enum VisualFixtureState: String, CaseIterable, Sendable {
    case populated
    case empty
    case loading
    case stale
    case offline
    case denied
    case recoverableError = "recoverable-error"
    case locked
    case destructiveConfirmation = "destructive-confirmation"
}

/// Deterministic, launch-argument driven fixtures used by screenshot and UI
/// tests. The production app never enters one of these states implicitly.
public struct VisualFixture: Equatable, Identifiable, Sendable {
    public static let launchArgumentPrefix = "-LIFEBOARD_VISUAL_FIXTURE="

    public let root: VisualFixtureRoot
    public let state: VisualFixtureState

    public var id: String { "\(root.rawValue).\(state.rawValue)" }
    public var launchArgument: String { "\(Self.launchArgumentPrefix)\(root.rawValue):\(state.rawValue)" }

    public init(root: VisualFixtureRoot, state: VisualFixtureState) {
        self.root = root
        self.state = state
    }

    public init?(arguments: [String]) {
        guard let argument = arguments.first(where: { $0.hasPrefix(Self.launchArgumentPrefix) }) else { return nil }
        let payload = argument.dropFirst(Self.launchArgumentPrefix.count)
        let components = payload.split(separator: ":", maxSplits: 1).map(String.init)
        guard components.count == 2,
              let root = VisualFixtureRoot(rawValue: components[0]),
              let state = VisualFixtureState(rawValue: components[1]) else { return nil }
        self.init(root: root, state: state)
    }

    public static let catalog: [VisualFixture] = VisualFixtureRoot.allCases.flatMap { root in
        VisualFixtureState.allCases.map { state in
            VisualFixture(root: root, state: state)
        }
    }
}

/// A deterministic appearance override used only when a screenshot/UI-test
/// launch argument is present. Keeping this separate from user preferences
/// lets the evidence suite exercise comfort modes without mutating Simulator
/// global settings or changing production behavior.
/// Screenshot/UI-test-only phase override. It is intentionally launch-argument
/// driven and never persisted to presentation preferences.
public struct CelestialPhaseFixture: Equatable, Sendable {
    public static let launchArgumentPrefix = "-LIFEBOARD_CELESTIAL_PHASE="
    public let phase: CelestialPhase

    public static var active: Self? { Self(arguments: ProcessInfo.processInfo.arguments) }

    public init(phase: CelestialPhase) {
        self.phase = phase
    }

    public init?(arguments: [String]) {
        guard let argument = arguments.first(where: { $0.hasPrefix(Self.launchArgumentPrefix) }),
              let phase = CelestialPhase(rawValue: String(argument.dropFirst(Self.launchArgumentPrefix.count))) else {
            return nil
        }
        self.phase = phase
    }

    public var launchArgument: String { "\(Self.launchArgumentPrefix)\(phase.rawValue)" }
}

public struct VisualFixtureSurface: View {
    public let fixture: VisualFixture

    public init(fixture: VisualFixture) {
        self.fixture = fixture
    }

    public var body: some View {
        ZStack {
            Color.clear.ignoresSafeArea()
            StatusSurface(
                state: statusState,
                title: copy.title,
                message: copy.message,
                actionTitle: copy.action
            ) {}
            .padding(16)
            .frame(maxWidth: 520)
        }
        .accessibilityIdentifier("fixture.\(fixture.id)")
    }

    private var statusState: StatusSurface.State {
        switch fixture.state {
        case .populated, .empty: .empty
        case .loading: .loading
        case .stale: .stale
        case .offline: .offline
        case .denied: .denied
        case .recoverableError: .recoverableError
        case .locked: .locked
        case .destructiveConfirmation: .destructiveConfirmation
        }
    }

    private var copy: (title: String, message: String, action: String?) {
        let rootName = fixture.root.rawValue.capitalized
        return switch fixture.state {
        case .populated: (rootName, "Sample content.", nil)
        case .empty: ("Nothing here yet", "", "Add")
        case .loading: ("Loading…", "", nil)
        case .stale: ("Not up to date", "Showing the last saved view.", "Refresh")
        case .offline: ("Offline", "Changes sync when you’re back online.", "Try again")
        case .denied: ("Access is off", "Turn it on in Settings.", "Open Settings")
        case .recoverableError: ("Couldn’t load \(rootName)", "Nothing was lost.", "Try again")
        case .locked: ("Locked", "", "Unlock")
        case .destructiveConfirmation: ("Delete this?", "This can’t be undone.", "Delete")
        }
    }
}

public struct StatusSurface: View {
    public enum State: Equatable, Sendable {
        case loading
        /// Nothing here yet, and that is a fine place to be — a successful
        /// empty. Offers one next step.
        case empty
        /// Nothing has been *recorded*. Distinct from `empty` (which is about a
        /// collection) and from a zero (which is a measurement). DESIGN.md:
        /// "Never infer completion, health, wellbeing, or urgency from missing
        /// evidence", and "unknown data is not zero".
        case noRecord
        case stale
        case offline
        case denied
        /// Not supported on this device, OS version, or region. Nothing the
        /// person can do, so this state never offers a retry.
        case unavailable
        case recoverableError
        case locked
        case destructiveConfirmation
    }

    /// How much room the surface takes.
    ///
    /// `.compact` exists so a state can replace a *row* rather than a screen.
    /// The 42 raw `ContentUnavailableView` call sites in the app are mostly
    /// inline: a full-height empty state inside a list section is why screens
    /// reached for their own one-off instead of this type.
    public enum Density: Equatable, Sendable {
        case standard
        case compact
    }

    private let state: State
    private let title: String
    private let message: String
    private let density: Density
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(
        state: State,
        title: String,
        message: String,
        density: Density = .standard,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.state = state
        self.title = title
        self.message = message
        self.density = density
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        Group {
            if density == .compact {
                // No PaperSection: a compact state sits inside a section that
                // already has its own surface, and nesting one card inside
                // another is exactly what DESIGN.md's "don't nest cards" rule
                // is about.
                inner
            } else {
                PaperSection { inner }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lifeboard.status.\(accessibilityIdentifierSuffix)")
    }

    private var inner: some View {
        HStack(alignment: .top, spacing: density == .compact ? 10 : 12) {
            statusIcon
                .frame(width: density == .compact ? 20 : 28, height: density == .compact ? 20 : 28)

            VStack(alignment: .leading, spacing: density == .compact ? 2 : 5) {
                Text(title)
                    .font(density == .compact ? .subheadline.weight(.medium) : .headline)
                if message.isEmpty == false {
                    Text(message)
                        .font(density == .compact ? .caption : .subheadline)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let actionTitle, let action {
                    // Was `.buttonStyle(.lifeBoardChip)` — the canonical state
                    // surface, which every empty and error state in the product
                    // is supposed to route through, rendering its one action as
                    // a stock grey iOS capsule.
                    Button(actionTitle, action: action)
                        .buttonStyle(.lifeBoardChip)
                        .padding(.top, density == .compact ? 4 : 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, density == .compact ? 6 : 0)
    }

    @ViewBuilder
    private var statusIcon: some View {
        if state == .loading {
            ProgressView().controlSize(.small)
        } else {
            Image(systemName: systemImage)
                .lifeboardFont(.title2)
                .foregroundStyle(iconColor)
        }
    }

    private var systemImage: String {
        switch state {
        case .loading: "hourglass"
        case .empty: "sparkles"
        // Deliberately not "sparkles". An empty collection is an invitation;
        // an absent recording is simply a gap, and dressing it up as a
        // celebration is how an interface implies a measurement it never took.
        case .noRecord: "minus.circle"
        case .stale: "clock.arrow.circlepath"
        case .offline: "wifi.slash"
        case .denied: "hand.raised"
        case .unavailable: "circle.slash"
        case .recoverableError: "arrow.clockwise.circle"
        case .locked: "lock"
        case .destructiveConfirmation: "exclamationmark.triangle"
        }
    }

    private var iconColor: Color {
        switch state {
        case .recoverableError, .destructiveConfirmation:
            Color.lifeboard(.statusWarning)
        case .denied, .locked, .noRecord, .unavailable:
            // Quiet ink, never a status colour. These are absences, and
            // colouring an absence reads as a problem the person has to fix.
            Color.lifeboard(.textSecondary)
        default:
            Color.lifeboard(.accentPrimary)
        }
    }

    private var accessibilityIdentifierSuffix: String {
        switch state {
        case .loading: "loading"
        case .empty: "empty"
        case .noRecord: "noRecord"
        case .stale: "stale"
        case .offline: "offline"
        case .denied: "denied"
        case .unavailable: "unavailable"
        case .recoverableError: "error"
        case .locked: "locked"
        case .destructiveConfirmation: "confirmation"
        }
    }
}

private extension View {
    @ViewBuilder @MainActor
    func sceneTide(enabled: Bool, center: UnitPoint, trigger: Int, daypart: ResolvedDaypart) -> some View {
        if enabled {
            lifeboardCelestialTide(center: center, trigger: trigger, daypart: daypart)
        } else {
            self
        }
    }
}

private struct FolioHorizon:View {
    let phase:CelestialPhase
    private static let planes:[CGImage?] = {
        guard let image = UIImage(named:"FolioRidge")?.cgImage else { return [] }
        let w = image.width / 2, h = image.height / 2
        return (0..<4).map { i in
            image.cropping(to:CGRect(x:(i%2)*w+2,y:(i/2)*h+2,width:w-4,height:h-4))
        }
    }()
    private var quadrant:Int {
        switch phase {
        case .dawn,.morning: return 0
        case .midday: return 1
        case .goldenHour: return 2
        case .twilight,.night: return 3
        }
    }
    var body:some View {
        if Self.planes.indices.contains(quadrant), let image = Self.planes[quadrant] {
            GeometryReader { proxy in
                Image(decorative:image,scale:1)
                    .resizable().scaledToFill()
                    .frame(width:proxy.size.width,height:proxy.size.height)
                    .clipped()
                    .id(quadrant).transition(.opacity)
            }
        }
    }
}
