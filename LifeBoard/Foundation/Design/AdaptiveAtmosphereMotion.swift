import SwiftUI

// The atmosphere's motion budget, split out of `AdaptiveAtmosphere` so the
// view type stays inside the file-size ratchet's per-type ceiling — the
// metric that predicts the `-Onone` launch crash.
extension AdaptiveAtmosphere {
    struct ScenicLayout: Equatable, Sendable {
        let width: CGFloat
        let minX: CGFloat
        var midX: CGFloat { minX + width / 2 }
    }

    func scenicLayout(for size: CGSize) -> ScenicLayout {
        let width = size.width >= 700 ? min(520, size.width) : size.width
        return ScenicLayout(width: width, minX: (size.width - width) / 2)
    }

    var celestialAmplitude: CGFloat {
        guard ambientPolicy.allowsIdleMotion else { return 0 }
        return switch comfortProfile {
        case .calm: 0
        case .balanced: 3
        case .playful: 4
        }
    }

    /// The ambient tier and parallax budget for this scene.
    var ambientPolicy: AmbientRenderingPolicy {
        _ = powerRevision
        let effectiveReduceMotion = reduceMotion || preferences?.fullMotionEnabled == false
            || VisualAppearanceFixture.active?.usesReducedMotion == true
            || (LifeBoardAnimation.areProcessAnimationsDisabled && !HomeReferenceClock.recordsMotion)
        return AmbientRenderingPolicy.resolve(
            requestedTier: requestedTier,
            comfortProfile: comfortProfile,
            reduceMotion: effectiveReduceMotion
        )
    }

    var effectiveTier: AmbientRenderingTier { ambientPolicy.effectiveTier }

    /// Scroll-linked depth, in points.
    ///
    /// The shell already tracks root scroll for composer compression, so this
    /// reads the same observer rather than adding a second one. `maximumParallax`
    /// had zero readers in the entire codebase before this — the value was
    /// computed on every resolve and thrown away.
    var sampledParallaxOffset: CGFloat {
        guard !editing, let scrollObserver, ambientPolicy.allowsIdleMotion, placement.allowsIdleDrift else { return 0 }
        let travel = min(1, max(0, scrollObserver.sampledParallaxContentOffset / 420))
        return ambientPolicy.maximumParallax * travel * placement.idleDriftScale
    }

    func pseudoRandom(_ seed: Int) -> Double {
        let value = sin(Double(seed) * 12.9898) * 43_758.5453
        return value - floor(value)
    }
}

struct ScenicBudget {
    /// Preserve the native half/third-scale rounding unless it would exceed
    /// the allocation limit (608 × 1317 is 736 pixels over on a Plus).
    static func drawableSize(for bounds: CGSize, displayScale: CGFloat, detailed: Bool) -> CGSize {
        let limit: CGFloat = 800_000
        let scale = min(displayScale * (detailed ? 0.5 : 1.0 / 3.0),
                        sqrt(limit / (bounds.width * bounds.height)))
        var width = max(1, (bounds.width * scale).rounded())
        var height = max(1, (bounds.height * scale).rounded())
        if width * height > limit {
            width = max(1, (bounds.width * scale).rounded(.down))
            height = max(1, (bounds.height * scale).rounded(.down))
        }
        return CGSize(width: width, height: height)
    }

    private(set) var reduced = false
    private var pressure: UInt16 = 0
    private var stableSince: Double?

    /// Two sustained overloads lead to the lightweight landscape. A short
    /// scheduling hitch cannot permanently turn down the next scene.
    mutating func observe(seconds: Double, at now: Double, canPromote: Bool) -> Bool {
        pressure = ((pressure << 1) | (seconds > 0.008 ? 1 : 0)) & 0xFFF
        if pressure.nonzeroBitCount >= 8 {
            pressure = 0
            stableSince = nil
            if reduced { return true }
            reduced = true
        }
        if reduced && canPromote && seconds > 0 && seconds < 0.004 {
            if stableSince == nil { stableSince = now }
            if now - (stableSince ?? now) >= 10 { reduced = false; stableSince = nil }
        } else { stableSince = nil }
        return false
    }
}

/// One consumer owns temporal history. While it waits for the compositor,
/// keep only the most recent pose. No Metal or UI call happens under this lock.
nonisolated final class ScenicMailbox<Value: Sendable>: @unchecked Sendable {
    enum Admission { case start, pending, replaced, retired }
    private let lock = NSLock()
    private var busy = false
    private var retired = false
    private var pending: Value?

    func offer(_ value: Value) -> Admission {
        lock.withLock {
            guard !retired else { return .retired }
            if !busy {
                busy = true
                return .start
            }
            let result: Admission = pending == nil ? .pending : .replaced
            pending = value
            return result
        }
    }

    /// After a blocked acquisition, refresh the pose of the *current*
    /// submission. It still owns the worker until GPU completion. A new
    /// offer arriving after this point occupies the single waiting slot.
    func takePendingPose(if eligible: (Value) -> Bool) -> Value? {
        lock.withLock {
            guard let value = pending, eligible(value) else { return nil }
            pending = nil
            return value
        }
    }

    /// The consumer hands ownership directly to the pending pose on completion.
    func finish() -> Value? {
        lock.withLock {
            let next = pending
            pending = nil
            busy = next != nil
            return next
        }
    }

    var isRetired: Bool { lock.withLock { retired } }

    func retire() {
        lock.withLock {
            retired = true
            pending = nil
        }
    }
}

extension EnvironmentValues {
    @Entry var ambientActivityClock: AmbientActivityClock? = nil
    @Entry var scenicInset = false
    #if DEBUG
    @Entry var previewPlacement: AtmospherePlacement? = nil
    #endif
}

/// Each window owns its visibility, cadence and shared card lighting.
/// Inactivity reduces work without stopping time.
@MainActor
@Observable
final class AmbientActivityClock {
    static let idleInterval: Duration = .seconds(5)
    @ObservationIgnored lazy var scenicDriver = ScenicDriver(clock: self)
    private(set) var cover = SkyLight.cover(0)
    private(set) var streaming = false
    private var foreground: [UUID] = []
    var foregroundID: UUID? { foreground.last }
    var hasForeground: Bool { !foreground.isEmpty }

    /// The newest visible presentation owns the light. Removing it reveals
    /// the previous owner even when sheets dismiss in the opposite order.
    func setForeground(_ id: UUID, visible: Bool) {
        if visible {
            if !foreground.contains(id) { foreground.append(id) }
        } else if let index = foreground.firstIndex(of: id) {
            foreground.remove(at: index)
        }
    }

    /// Where each root header's parts stand, in window points.
    private(set) var headerFrames: [AtmospherePlacement: [HeaderPart: CGRect]] = [:]
    @ObservationIgnored private var streams = Set<UUID>()
    @ObservationIgnored private var phase = AmbientVisualPhase()
    @ObservationIgnored private var active = true

    // Use a monotonic source even when the time of day changes. Pausing
    // excludes invisible time without restarting the flock at its first pose.
    private var instant: Date { Date(timeIntervalSinceReferenceDate: CACurrentMediaTime()) }
    var time: TimeInterval { phase.time(at: instant) }

    func setActive(_ value: Bool) {
        active = value
        if !active { responseStart = nil }
        phase.setPaused(!active || isCovered, at: instant)
    }

    func setStream(_ key: UUID, active: Bool) {
        if active { streams.insert(key) } else { streams.remove(key) }
        streaming = !streams.isEmpty
        if streaming { responseStart = nil }
    }

    func setHeader(_ part: HeaderPart, frame: CGRect?, for placement: AtmospherePlacement) {
        if headerFrames[placement]?[part] != frame { headerFrames[placement, default: [:]][part] = frame }
    }

    func updateLight(_ value: Double) {
        // Updates below one shade step cannot be perceived on the cards.
        // The Metal lighting and celestial positions still use the exact phase.
        if abs(cover - value) >= 1.0 / 255 { cover = value }
    }

    /// True once nobody has touched the app for `idleInterval`.
    private(set) var isIdle = false
    @ObservationIgnored private var responseStart: TimeInterval?

    // Share only a bounded timestamp. The observer never records input data
    // or intercepts a gesture. Scrolling only adjusts the motion cadence.
    func beginInteraction() {
        noteInteraction()
        guard active, !isCovered, !streaming else { return }
        let now = time
        if let responseStart, now - responseStart < 0.32 { return }
        responseStart = now
    }

    func responseAge(at sample: Double) -> Float {
        guard active, !isCovered, !streaming, let responseStart else { return -1 }
        let age = sample - responseStart
        return age >= 0 && age < 1.6 ? Float(age) : -1
    }

    /// True while a full-screen presentation hides the shell.
    private(set) var isCovered = false

    @ObservationIgnored private var idleTask: Task<Void, Never>?
    @ObservationIgnored private var lastRearm: ContinuousClock.Instant?

    init() {
        rearm()
    }

    /// Call on any touch. Cheap enough for every `touchesMoved`: the idle
    /// timer is rearmed at most once a second, and observers are invalidated
    /// only on the idle → active transition.
    func noteInteraction() {
        if isIdle { isIdle = false }
        let now = ContinuousClock.now
        if let lastRearm, idleTask != nil, now - lastRearm < .seconds(1) { return }
        rearm()
    }

    func setCovered(_ covered: Bool) {
        guard isCovered != covered else { return }
        isCovered = covered
        if covered { responseStart = nil }
        phase.setPaused(!active || isCovered, at: instant)
    }

    private func rearm() {
        lastRearm = ContinuousClock.now
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: Self.idleInterval)
            guard Task.isCancelled == false else { return }
            self?.isIdle = true
        }
    }
}

/// All periods are in seconds. Slow layers share uptime with the Metal pass,
/// independently of dropped frames and the user's clock or time zone.
nonisolated enum SkyLight {
    static func cover(_ t: Double) -> Double {
        0.39 + 0.21 * sin(t / 9.3) - 0.16 * cos(t / 14.1)
    }

    static func cloudShift(_ time: Double, distant: Bool) -> Double {
        // Park the seam inside the two overlapping banks. Both stay in
        // bounds even at maximum displacement in either direction.
        distant ? 0.42 + wind(time * 0.53 + 8) * 0.55 : 0.12 + wind(time)
    }

    static func wind(_ t: Double) -> Double {
        0.018 * sin(t / 9.4) + 0.002 * sin(t / 17.6)
    }
}

/// Two seamless cloud banks and six individually posed silhouettes. The
/// canvas only covers the sky and never shares a render target with text.
struct SkyDetails: View {
    let time: Double
    let lunar: Bool
    let birds: Bool

    // Match the physical sky pass and the lightweight Canvas fallback.
    static let highlight: Color = .white
    static let silhouette = Color(red: 0.09, green: 0.19, blue: 0.22)
    static func halo(lunar: Bool) -> Color {
        lunar ? Color(red: 0.68, green: 0.83, blue: 1) : Color(red: 1, green: 0.81, blue: 0.44)
    }

    static let cloud: UIImage? = {
        guard let data = NSDataAsset(name: "SkyCloud")?.data, data.count == 768 * 256,
              let provider = CGDataProvider(data: data as CFData),
              let mask = CGImage(width: 768, height: 256, bitsPerComponent: 8, bitsPerPixel: 8,
                                 bytesPerRow: 768, space: CGColorSpaceCreateDeviceGray(),
                                 bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider, decode: nil,
                                 shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 768, height: 256), format: format).image { context in
            let box = CGRect(x: 0, y: 0, width: 768, height: 256)
            context.cgContext.clip(to: box, mask: mask)
            UIColor(highlight).setFill()
            context.fill(box)
        }
    }()

    static let flock: [(Double, Double, Double)] = [
        (0.256, 0.757, 3.9), (0.284, 0.694, 4.4), (0.317, 0.655, 3.5),
        (0.353, 0.714, 4.8), (0.384, 0.67, 3.3), (0.411, 0.616, 3.0)
    ]

    static func flightPath(time: Double, size: CGSize, origin: CGPoint) -> CGPath {
        let path = CGMutablePath()
        for (i, bird) in flock.enumerated() {
            let phase = Double(i) * 1.82
            let glide = time * (0.47 + 0.036 * Double(i)) + phase
            let x = size.width * bird.0 - origin.x + bird.2 * 0.03 * sin(glide)
            let y = size.height * bird.1 - origin.y + 0.02 * cos(glide * 0.91)
            let bank = 0.012 * sin(glide * 1.22)
            let lift = max(0.0, cos(time * 0.91 + phase))
            let flap = lift * lift * lift * sin(time * 4.2 + phase)
            let rise = 1.5 + 0.012 * flap
            let wing = bird.2
            path.move(to: CGPoint(x: x - wing, y: y - rise + bank))
            path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - wing * 0.4, y: y - rise - 0.8))
            path.addQuadCurve(to: CGPoint(x: x + wing, y: y - rise - bank),
                              control: CGPoint(x: x + wing * 0.38, y: y - rise - 0.55))
        }
        return path
    }

    var body: some View {
        let cloud = Self.cloud
        Canvas { context, size in
            if let cloud {
                let veil = context.resolve(Image(uiImage: cloud))
                for i in 0...1 {
                    let shift = SkyLight.cloudShift(time, distant: i != 0) * size.width
                    let y = i == 0 ? 0 : size.height * 0.41
                    context.opacity = (lunar ? 0.08 : 0.24) * (i == 0 ? 1 : 0.72)
                    for x in [shift - size.width, shift] {
                        context.draw(veil, in: CGRect(x: x, y: y, width: size.width, height: size.height - y))
                    }
                }
            }
            guard birds else { return }
            context.opacity = lunar ? 0.46 : 0.76
            let path = Path(Self.flightPath(time: time, size: size, origin: .zero))
            context.stroke(path, with: .color(lunar ? Self.highlight : Self.silhouette),
                               style: StrokeStyle(lineWidth: 0.94, lineCap: .round, lineJoin: .round))
        }
        .mask(LinearGradient(colors: [.black, .black, .black, .black, .clear], startPoint: .top, endPoint: .bottom))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// A visual phase clock. Pausing this clock never changes domain or calendar time.
struct AmbientVisualPhase: Sendable {
    private var pausedAt: Date?
    private var excludedDuration: TimeInterval = 0

    func time(at date: Date) -> TimeInterval {
        (pausedAt ?? date).timeIntervalSinceReferenceDate - excludedDuration
    }

    mutating func setPaused(_ paused: Bool, at date: Date) {
        if paused {
            if pausedAt == nil { pausedAt = date }
        } else if let stopped = pausedAt {
            excludedDuration += date.timeIntervalSince(stopped)
            pausedAt = nil
        }
    }
}

extension AmbientRenderingTier {
    @MainActor static func initial(in defaults: UserDefaults, allowPreview: Bool) -> Self {
        #if DEBUG
        // A preview must never rewrite the user's saved choice.
        if allowPreview && DepthPreview.enabled { return .enhanced3D }
        #endif
        if let value = defaults.string(forKey: FoundationPreferenceKey.renderingTier),
           let saved = Self(rawValue: value) { return saved }
        #if DEBUG || LIFEBOARD_ADAPTIVE_DEPTH_DEFAULT
        return .enhanced3D
        #else
        return .ambient2D
        #endif
    }
}


/// Window-local scheduling for all visible Metal surfaces. An embedded
/// settings preview shares the background's pulse, never its history.
@MainActor
final class ScenicDriver {
    private struct Listener {
        weak var view: ScenicSkyView?
        var idle: Bool
    }

    private final class Target: NSObject {
        weak var driver: ScenicDriver?
        @MainActor @objc func idle(_ timer: Timer) {
            guard let driver, driver.timer === timer else { timer.invalidate(); return }
            #if DEBUG
            if DepthPreview.collecting {
                let now = CACurrentMediaTime()
                let count = 1 + max(0, Int((now - driver.nextDeadline) / timer.timeInterval))
                ScenicPulse.current = .init(deadline: driver.nextDeadline, delivered: now, events: count)
                driver.nextDeadline += timer.timeInterval * Double(count)
                ScenicPulse.event("TimerDelivery")
            }
            defer { ScenicPulse.current = nil }
            #endif
            driver.tick()
        }

        @MainActor @objc func refresh(_ link: CADisplayLink) {
            guard let driver else { link.invalidate(); return }
            driver.tick()
        }
    }

    private weak var clock: AmbientActivityClock?
    private let target = Target()
    private var listeners: [Listener] = []
    private var display: CADisplayLink?
    private var timer: Timer?
    #if DEBUG
    private var nextDeadline = 0.0
    #endif

    init(clock: AmbientActivityClock?) {
        self.clock = clock
        target.driver = self
    }

    var surfaceCount: Int { listeners.count }
    var isIdling: Bool { timer != nil }
    var isInteractive: Bool { display != nil }

    func update(_ view: ScenicSkyView, idle: Bool) {
        if let index = listeners.firstIndex(where: { $0.view === view }) {
            guard listeners[index].idle != idle else { return }
            listeners[index].idle = idle
        } else {
            listeners.append(Listener(view: view, idle: idle))
        }
        schedule()
    }

    func remove(_ view: ScenicSkyView) {
        listeners.removeAll { $0.view == nil || $0.view === view }
        schedule()
    }

    private func schedule() {
        let interactive = listeners.contains { !$0.idle }
        if !interactive {
            display?.invalidate()
            display = nil
        }
        if interactive || listeners.isEmpty {
            timer?.invalidate()
            timer = nil
        }
        guard !listeners.isEmpty, display == nil, timer == nil else { return }
        if interactive {
            let link = CADisplayLink(target: target, selector: #selector(Target.refresh(_:)))
            link.preferredFramesPerSecond = 30
            link.add(to: .main, forMode: .common)
            display = link
        } else {
            // Join the same common modes as the interactive display link.
            // The run loop can deliver directly, without first draining the
            // main dispatch queue. A delayed wake renders only the latest pose.
            let interval = 0.045
            #if DEBUG
            nextDeadline = CACurrentMediaTime() + interval
            #endif
            let timer = Timer(timeInterval: interval, target: target,
                              selector: #selector(Target.idle(_:)), userInfo: nil, repeats: true)
            timer.fireDate = Date(timeIntervalSinceNow: interval)
            timer.tolerance = 0.001
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func tick() {
        let instant = clock?.time ?? CACurrentMediaTime()
        var expired = false
        for listener in listeners {
            guard let view = listener.view else { expired = true; continue }
            view.tick(at: instant)
        }
        if expired {
            listeners.removeAll { $0.view == nil }
            schedule()
        }
    }
}
