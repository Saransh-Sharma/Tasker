import SwiftUI

/// A single displacement envelope for both renderers. Travel belongs to
/// the visible disc, never to its larger, transparent image bounds.
nonisolated enum ScenicMotion {
    static func discOffset(time: Double, amplitude: CGFloat, diameter: CGFloat, travel: CGFloat) -> CGPoint {
        let radius = min(amplitude, diameter * AmbientMotionBudget.maximumAmplitudeFraction)
        let scroll = min(1, max(0, travel / 16))
        return CGPoint(x: sin(time / 10.3) * radius * 0.70,
                       y: (sin(time / 13.7) * 0.42 + scroll * 0.28) * radius)
    }

    static func starlight(time: Double, index: Int) -> Double {
        let phase = Double(index) * 2.39
        let strength = index.isMultiple(of: 3) ? 0.17 : 0.05
        return 0.60 + strength * sin(time / (1.8 + Double(index % 4) * 0.39) + phase)
    }

    static func glint(time: Double, index: Int) -> Double {
        let phase = time / (1.24 + Double(index % 3) * 0.23) + Double(index) * 2.18
        let pulse = (1 + sin(phase)) * 0.5
        return 0.40 + 0.60 * pulse * pulse
    }
}

/// The same water mask as the depth pass, sampled only where a short
/// reflection could fall. A missing mask simply omits the extra detail.
struct ScenicWater {
    static let shared = ScenicWater()
    private let bytes = NSDataAsset(name: "SkyGeometry")?.data

    func contains(x: CGFloat, y: CGFloat, halfWidth: CGFloat) -> Bool {
        guard let bytes, bytes.count == 768 * 1551 * 4,
              y >= 0, y < 1, x - halfWidth >= 0, x + halfWidth < 1 else { return false }
        let row = Int(y * 1551) * 768
        let start = Int((x - halfWidth) * 768), end = Int((x + halfWidth) * 768)
        for u in start...end where bytes[(row + u) * 4 + 3] < 242 { return false }
        return true
    }
}

/// Adds light only to the visible part of the actual lake. Match the crop of
/// the scaled-to-fill plate on split view, in landscape and on iPad.
struct ScenicReflections: View {
    let time: Double
    let discX: CGFloat
    let lunar: Bool
    let translation: CGFloat

    var body: some View {
        let water = ScenicWater.shared
        Canvas { context, size in
            let width = max(size.width, size.height * 768 / 1551)
            let height = width * 1551 / 768
            let source = 0.5 + (discX - size.width * 0.5) / width
            let light = Color(lifeboardHex: lunar ? SceneHex.starCool : SceneHex.starWarm)
            for i in 0..<21 {
                let factor = CGFloat(i) / 21
                let v = 0.49 + 0.35 * factor
                let u = source + (0.018 + 0.088 * factor) * sin(Double(i) * 2.54)
                let x = (u - 0.5) * width + size.width / 2
                let y = (v - 0.5) * height + size.height / 2 + translation
                guard y > 0, y < size.height else { continue }
                let half = (0.008 + 0.004 * CGFloat(i % 5)) * (1 - 0.32 * factor)
                guard water.contains(x: u, y: v, halfWidth: half) else { continue }
                let spark = ScenicMotion.glint(time: time, index: i)
                let line = CGRect(x: x - half * width, y: y, width: 2 * half * width, height: 0.8 + factor)
                let opacity = spark * (lunar ? 0.52 : 0.70) * (1 - factor * 0.64)
                context.fill(Path(ellipseIn: line), with: .color(light.opacity(opacity)))
            }
        }
    }
}

/// A visible foreground illustration or running Focus dial takes the
/// window's one ambient slot. Hidden siblings observe ownership, never time.
struct ScenicForegroundTimeline<Content: View>: View {
    let active: Bool
    let holdsWhilePaused: Bool
    let content: (TimeInterval) -> Content

    init(active: Bool, holdsWhilePaused: Bool = true, @ViewBuilder content: @escaping (TimeInterval) -> Content) {
        self.active = active
        self.holdsWhilePaused = holdsWhilePaused
        self.content = content
    }

    @Environment(PresentationPreferences.self) private var preferences: PresentationPreferences?
    @Environment(\.lifeBoardRootActivity) private var root
    @Environment(\.ambientActivityClock) private var clock
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var id = UUID()
    @State private var visible = false
    @State private var editing = false
    @State private var powerRevision = 0

    private var canMove: Bool {
        _ = powerRevision
        let policy = AmbientRenderingPolicy.resolve(
            requestedTier: preferences?.renderingTier ?? .ambient2D,
            comfortProfile: preferences?.comfortProfile ?? .balanced,
            reduceMotion: reduceMotion || preferences?.fullMotionEnabled == false
                || VisualAppearanceFixture.active?.usesReducedMotion == true
        )
        return policy.allowsIdleMotion && !HomeReferenceClock.freezesArtwork
            && (!LifeBoardAnimation.areProcessAnimationsDisabled || HomeReferenceClock.recordsMotion)
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
            && !editing && clock?.streaming != true
    }

    var body: some View {
        let owns = visible && phase == .active && root.performsContinuousWork && (active || holdsWhilePaused)
        let moving = owns && active && canMove && (clock == nil || clock?.foregroundID == id)
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !moving)) { _ in
            content(moving ? CACurrentMediaTime() : 0)
        }
        .modifier(VisualTimelineRegistration(isActive: moving))
        .onChange(of: owns, initial: true) { _, new in clock?.setForeground(id, visible: new) }
        .onScrollVisibilityChange(threshold: 0.001) { visible = $0 }
        .onAppear { visible = true }
        .onDisappear { visible = false; clock?.setForeground(id, visible: false) }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in powerRevision &+= 1 }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in powerRevision &+= 1 }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in editing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in editing = false }
    }
}
