@preconcurrency import MetalKit
import SwiftUI

struct ScenicFrame: Sendable {
    let asset: String
    let placement: AtmospherePlacement
    let inset: Bool
    let time: TimeInterval
    let translation: CGFloat
    let highQuality: Bool
    let disc: CGPoint
    let lunar: Bool
    let dark: Bool
    let responseAge: Float
    #if DEBUG
    var submission: ScenicProbe.Submission?
    #endif
}

/// Metal textures are immutable once published. Only the draw queue enters
/// this pool. A purge releases its references, never an in-flight command's.
private final class ScenicTexturePool: @unchecked Sendable {
    private let lock = NSLock()
    private let device: MTLDevice
    private let data: (String) -> Data?
    private var common: [MTLTexture] = []
    private var phases: [(String, MTLTexture)] = []

    init(device: MTLDevice, data: @escaping (String) -> Data?) {
        self.device = device
        self.data = data
    }

    func purge() {
        lock.lock()
        defer { lock.unlock() }
        common.removeAll()
        phases.removeAll()
    }

    // Two phase plates keep crossfades and canceled back swipes warm. Four
    // shared maps plus those plates consume at most 14.2 MiB per device.
    func textures(for name: String) -> [MTLTexture]? {
        lock.lock()
        defer { lock.unlock() }
        if common.isEmpty {
            guard let geo = load("SkyGeometry",768,1551),
                  let film = load("SkyFilm",32,32,depth: 32),
                  let clouds = load("SkyCloud",768,256,mono: true),
                  let waves = load("SkyReservoir",256,256) else { return nil }
            common = [geo,film,clouds,waves]
        }
        if let i = phases.firstIndex(where: { $0.0 == name }) {
            if i != 0 { phases.swapAt(0,i) }
        } else {
            guard let plate = load(name,768,1551) else { return nil }
            if phases.count == 2 { phases.removeLast() }
            phases.insert((name,plate),at: 0)
        }
        return [phases[0].1] + common
    }

    private func load(_ name: String, _ w: Int, _ h: Int, depth: Int = 1, mono: Bool = false) -> MTLTexture? {
        let stride = w * (mono ? 1 : 4)
        guard let bytes = data(name), bytes.count == h * stride * depth else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: mono ? .r8Unorm : .rgba8Unorm,
                                                            width: w, height: h, mipmapped: false)
        if depth > 1 { desc.textureType = .type3D; desc.depth = depth }
        desc.usage = .shaderRead
        desc.storageMode = .shared
        guard let map = device.makeTexture(descriptor: desc) else { return nil }
        bytes.withUnsafeBytes { raw in
            map.replace(region: MTLRegionMake3D(0,0,0,w,h,depth), mipmapLevel: 0, slice: 0,
                        withBytes: raw.baseAddress!, bytesPerRow: stride,
                        bytesPerImage: depth > 1 ? stride * h : 0)
        }
        return map
    }
}
// End of portable texture pool.

/// Only one job can own this state. A resize or asset switch retires the entire
/// renderer. Its completion cannot publish to the new view generation.
private final class ScenicRenderer: @unchecked Sendable {
    #if DEBUG
    var probe: ScenicProbe?
    #endif
    let layer: CAMetalLayer
    let device: MTLDevice
    let asset: String
    let size: CGSize
    private static let pipeline: MTLComputePipelineState? = {
        guard let device = MTLCreateSystemDefaultDevice(),
              let fn = device.makeDefaultLibrary()?.makeFunction(name: "resolveScenicFrame") else { return nil }
        return try? device.makeComputePipelineState(function: fn)
    }()
    private static let bloom = !ProcessInfo.processInfo.arguments.contains("-LIFEBOARD_DISABLE_BLOOM")
    private static let temporal = !ProcessInfo.processInfo.arguments.contains("-LIFEBOARD_DISABLE_TAA")
    private static let shutter = !ProcessInfo.processInfo.arguments.contains("-LIFEBOARD_DISABLE_SHUTTER")
    static let pool = MTLCreateSystemDefaultDevice().map { device in
        ScenicTexturePool(device: device) { NSDataAsset(name: $0)?.data }
    }
    private static let queue = MTLCreateSystemDefaultDevice()?.makeCommandQueue()
    private var maps: [MTLTexture] = []
    private var history: [MTLTexture] = []
    private static let jitter: [SIMD2<Float>] = [SIMD2(-0.25,0.125), SIMD2(0.25,-0.125),
                                                  SIMD2(0.125,0.25), SIMD2(-0.125,-0.25)]
    private var sampleIndex = 0
    private var lastTime: Double?
    private var lastTranslation: CGFloat = 0

    init(_ layer: CAMetalLayer, device: MTLDevice, asset: String, size: CGSize) {
        self.layer = layer
        self.device = device
        self.asset = asset
        self.size = size
    }

    private func prepare() -> Bool {
        if !history.isEmpty { return true }
        let name = asset.replacingOccurrences(of: "Celestial", with: "Sky")
            .replacingOccurrences(of: "Background", with: "")
        guard let textures = Self.pool?.textures(for: name) else { return false }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
            width: Int(size.width), height: Int(size.height), mipmapped: false)
        desc.storageMode = .private
        desc.usage = [.shaderRead,.shaderWrite]
        guard let a = device.makeTexture(descriptor: desc), let b = device.makeTexture(descriptor: desc) else { return false }
        history = [a,b]
        maps = textures
        return true
    }

    private typealias Job = (frame: ScenicFrame, height: CGFloat, detailed: Bool,
                             completion: @Sendable (Double?) -> Void)
    private let mailbox = ScenicMailbox<Job>()
    private let worker = DispatchQueue(label: "LifeBoard.scenic.encode", qos: .userInitiated,
                                       autoreleaseFrequency: .workItem)

    func retire() { mailbox.retire() }

    func submit(_ frame: ScenicFrame, height: CGFloat, detailed: Bool,
                completion: @escaping @Sendable (Double?) -> Void) {
        let job: Job = (frame, height, detailed, completion)
        switch mailbox.offer(job) {
        case .start: enqueue(job)
        case .replaced:
            #if DEBUG
            probe?.skipped(at: CACurrentMediaTime())
            #endif
            break
        case .pending, .retired: break
        }
    }

    private func enqueue(_ job: Job) {
        worker.async { [self] in
            guard !mailbox.isRetired else { return }
            #if DEBUG
            job.frame.submission?.delivery?.worker = CACurrentMediaTime()
            #endif
            draw(job.frame, height: job.height, detailed: job.detailed) { [self] cost in
                // Release at GPU completion, independent of UIKit callback latency.
                #if DEBUG
                job.frame.submission?.delivery?.finish = CACurrentMediaTime()
                #endif
                if cost == nil { mailbox.retire() }
                let newest = mailbox.finish()
                #if DEBUG
                job.frame.submission?.delivery?.released = CACurrentMediaTime()
                #endif
                if let newest { enqueue(newest) }
                job.completion(cost)
            }
        }
    }

    private func draw(_ frame: ScenicFrame, height: CGFloat, detailed: Bool,
                      completion: @escaping @Sendable (Double?) -> Void) {
        guard let pipeline = Self.pipeline, prepare(), let queue = Self.queue else { completion(nil); return }
        let requested = CACurrentMediaTime()
        let next = layer.nextDrawable()
        let acquired = CACurrentMediaTime()
        #if DEBUG
        probe?.acquired(at: acquired, requested: requested)
        #endif
        guard !mailbox.isRetired, let drawable = next, drawable.texture.width == Int(size.width),
              drawable.texture.height == Int(size.height),
              let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeComputeCommandEncoder()
        else { completion(nil); return }
        // A drawable can arrive several pulses late. Avoid rendering an
        // obsolete reflection and immediately replaying the waiting pose.
        // Leave a single late tick queued. Refresh only if the pose is at
        // least two interactive ticks newer and uses the same configuration.
        // The original submission still reports the entire drawable wait.
        var pose = frame
        if acquired - requested > 0.045, let newer = mailbox.takePendingPose(if: {
            $0.height == height && $0.detailed == detailed && $0.frame.time - frame.time >= 2.0 / 30
        }) {
            pose = newer.frame
            #if DEBUG
            pose.submission = frame.submission
            probe?.skipped(at: acquired, refreshed: true)
            #endif
        }
        let frame = pose
        let dt = frame.time - (lastTime ?? frame.time)
        let valid = dt > 0 && dt < 0.18 && abs(frame.translation - lastTranslation) < 24
        let aspect = Float(size.width / size.height) * 1551 / 768
        let sx = min(1,aspect), sy = min(1,1/aspect)
        let offset = valid && Self.temporal ? Self.jitter[sampleIndex % 4] : .zero
        let t = Float(frame.time.truncatingRemainder(dividingBy: 32) * .pi / 16)
        let x = (Float(frame.disc.x)-0.5)*sx+0.5
        let y = (Float(frame.disc.y)-0.5)*sy+0.5
        var params = (SIMD4<Float>(sx,sy,(1-sx)/2,(1-sy)/2),
                      SIMD4<Float>(t,t-Float(dt)*Float.pi/16,Float(max(dt,0.001)),Float(SkyLight.cover(frame.time))),
                      SIMD4<Float>(offset.x,offset.y,Float((lastTranslation-frame.translation)/height),valid ? 1 : 0),
                      SIMD4<Float>(x,y,Float(SkyLight.wind(frame.time)),frame.lunar ? 1 : 0),
                      SIMD4<Float>(detailed && Self.bloom ? 1 : 0, frame.dark ? 1 : 0,
                                   Self.temporal ? 1 : 0, detailed && Self.shutter ? 1 : 0),
                      SIMD4<Float>(frame.responseAge, detailed ? 1 : 0, 0, 0))
        encoder.setComputePipelineState(pipeline)
        encoder.setTextures([maps[0],history[sampleIndex % 2],history[1-sampleIndex % 2],
                             drawable.texture,maps[1],maps[2],maps[3],maps[4]],range: 0..<8)
        encoder.setBytes(&params,length: MemoryLayout.size(ofValue: params),index: 0)
        encoder.dispatchThreadgroups(MTLSize(width: (Int(size.width)+7)/8, height: (Int(size.height)+7)/8, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: 8,height: 8,depth: 1))
        encoder.endEncoding()
        sampleIndex += 1
        lastTime = frame.time
        lastTranslation = frame.translation
        #if DEBUG && !targetEnvironment(simulator)
        if let probe {
            drawable.addPresentedHandler { drawable in
                probe.record(presentation: drawable.presentedTime, submission: frame.submission)
            }
        }
        #endif
        buffer.present(drawable)
        #if DEBUG
        let encoded = CACurrentMediaTime()
        let timing = probe
        #endif
        buffer.addCompletedHandler { command in
            #if DEBUG
            let callback = CACurrentMediaTime()
            if let submission = frame.submission {
                timing?.returned(submission, requested: requested, acquired: acquired,
                                 encoded: encoded, callback: callback, gpuEnd: command.gpuEndTime)
            }
            #endif
            completion(command.status == .completed ? command.gpuEndTime - command.gpuStartTime : nil)
        }
        buffer.commit()
    }
}

@MainActor
final class ScenicView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var surface: CAMetalLayer { layer as! CAMetalLayer }
    private var renderer: ScenicRenderer? {
        willSet { renderer?.retire() }
    }
    private let gpu = MTLCreateSystemDefaultDevice()
    private var budget = ScenicBudget()
    private var retryAfter: TimeInterval = 0
    private var failures = 0
    private var healthySince: TimeInterval?
    #if DEBUG
    private var measurement: ScenicMeasurement?
    #endif
    private var lastTick: TimeInterval?
    private var latest: ScenicFrame?

    override func layoutSubviews() {
        super.layoutSubviews()
        if let latest { render(latest) }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        // resolveScenicFrame always writes alpha 1. The layer mask still
        // feathers the portrait band on wide windows.
        isOpaque = true
        isHidden = true
        isUserInteractionEnabled = false
        surface.isOpaque = true
        surface.framebufferOnly = false
        surface.pixelFormat = .bgra8Unorm
        surface.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        // Keep only one GPU job in flight. Allow the compositor to retain
        // the previous pair while a glass-heavy frame is still on screen.
        surface.maximumDrawableCount = 3
        surface.allowsNextDrawableTimeout = true
        surface.device = gpu
        for notification in [UIApplication.didReceiveMemoryWarningNotification, UIApplication.didEnterBackgroundNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(releaseMemory),
                                                   name: notification, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

    @objc private func releaseMemory(_ note: Notification) {
        #if DEBUG
        measurement = nil
        #endif
        renderer = nil
        isHidden = true
        lastTick = nil
        if note.name == UIApplication.didReceiveMemoryWarningNotification {
            retryAfter = CACurrentMediaTime() + 10
            budget = ScenicBudget()
        }
        DispatchQueue.global(qos: .utility).async { ScenicRenderer.pool?.purge() }
    }

    private func drop(sustainedPressure: Bool = false) {
        #if DEBUG
        measurement?.interrupt(reason: sustainedPressure ? "sustainedPressure" : "gpuFailure")
        measurement = nil
        #endif
        renderer = nil
        isHidden = true
        healthySince = nil
        failures += 1
        retryAfter = failures > 1 ? .infinity : CACurrentMediaTime() + 10
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        #if DEBUG
        measurement = nil
        #endif
        renderer = nil
        isHidden = true
        failures = 0
        healthySince = nil
        retryAfter = 0
        lastTick = nil
        if let latest, window != nil { render(latest) }
    }

    func render(_ frame: ScenicFrame) {
        latest = frame
        guard window != nil, bounds.width > 1, bounds.height > 1,
              CACurrentMediaTime() >= retryAfter, let device = gpu else { return }
        let detailed = frame.highQuality && !budget.reduced
        let size = ScenicBudget.drawableSize(for: bounds.size, displayScale: traitCollection.displayScale,
                                             detailed: detailed)
        #if DEBUG
        if DepthPreview.collecting {
            let target = ScenicMeasurement.Target(frame: frame, viewport: bounds.size, scale: traitCollection.displayScale)
            if measurement?.target != target {
                // Retire the old worker too. Its presentation handlers keep
                // their original probe, even if both scenes use the same art.
                renderer = nil
                measurement = ScenicMeasurement(target: target)
            }
        }
        #endif
        if renderer?.asset != frame.asset || renderer?.size != size {
            surface.drawableSize = size
            renderer = ScenicRenderer(surface,device: device,asset: frame.asset,size: size)
            #if DEBUG
            renderer?.probe = measurement?.probe
            #endif
            lastTick = nil
        }
        guard let renderer, lastTick != frame.time else { return }
        lastTick = frame.time
        #if DEBUG
        var tagged = frame
        tagged.submission = measurement?.submission()
        let frame = tagged
        #endif
        renderer.submit(frame, height: bounds.height, detailed: detailed) { [weak self, weak renderer] cost in
            #if DEBUG
            frame.submission?.delivery?.enqueue = CACurrentMediaTime()
            #endif
            Task { @MainActor in
                #if DEBUG
                if let delivery = frame.submission?.delivery {
                    delivery.entered = CACurrentMediaTime()
                    delivery.sleepAt = ScenicPulse.sleepAt
                    delivery.wokeAt = ScenicPulse.wokeAt
                }
                #endif
                guard let self, let renderer, self.renderer === renderer else { return }
                guard let cost else { self.drop(); return }
                if self.isHidden { self.isHidden = false }
                let now = CACurrentMediaTime()
                if self.failures > 0 {
                    if self.healthySince == nil { self.healthySince = now }
                    if now - (self.healthySince ?? now) >= 10 {
                        self.failures = 0
                        self.healthySince = nil
                    }
                }
                if self.budget.observe(seconds: cost, at: now, canPromote: frame.highQuality) {
                    self.drop(sustainedPressure: true)
                }
                #if DEBUG
                self.measurement?.completed(at: now, size: size, cost: cost, detailed: detailed,
                                            submission: frame.submission)
                #endif
            }
        }
    }
}

extension View {
    @ViewBuilder
    func observeScenicPanel(_ name: String) -> some View {
        #if DEBUG
        self.onAppear {
            guard HomeReferenceClock.freezesArtwork || HomeReferenceClock.recordsMotion else { return }
            DepthPreview.record(.panel, name)
        }
        #else
        self
        #endif
    }
}

// Two lightweight views straddle the stationary paper wash. They share one
// display clock and neither view sends a time value through the SwiftUI tree.
@MainActor final class ScenicOrbit {
    weak var body: ScenicOrbView?
    var centre: CGPoint = .zero
    var cloud: Double = 0

    func move(to point: CGPoint, cover: Double) {
        centre = point
        cloud = cover
        body?.place(point, cover)
    }
}

struct ScenicOrb: UIViewRepresentable {
    let orbit: ScenicOrbit
    let descriptor: AtmosphereDescriptor
    let placement: AtmospherePlacement
    let opacity: Double
    let lunar: Bool

    func makeUIView(context: Context) -> ScenicOrbView { ScenicOrbView() }
    func updateUIView(_ view: ScenicOrbView, context: Context) {
        orbit.body = view
        view.configure(self)
    }
}

@MainActor final class ScenicOrbView: UIView {
    private let sprite = CALayer()
    private let glow = CAGradientLayer()
    private var name: String?
    private var lunar = false
    private var diameterScale: CGFloat = 0
    private var strength = 1.0
    private var lastLevel = -1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.locations = [0.5,0.62,0.81,1]
        layer.addSublayer(glow)
        layer.addSublayer(sprite)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ value: ScenicOrb) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if name != value.descriptor.celestialAsset {
            name = value.descriptor.celestialAsset
            sprite.contents = UIImage(named: value.descriptor.celestialAsset)?.cgImage
            lastLevel = -1
        }
        if lunar != value.lunar { lastLevel = -1 }
        lunar = value.lunar
        strength = value.opacity
        let scale = value.descriptor.celestialScale * value.placement.celestialScaleMultiplier
        if diameterScale != scale {
            diameterScale = scale
            setNeedsLayout()
        }
        place(value.orbit.centre, value.orbit.cloud)
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let d = min(520, max(140, bounds.width * diameterScale))
        sprite.bounds = CGRect(x: 0, y: 0, width: d, height: d)
        glow.bounds = sprite.bounds
    }

    func place(_ point: CGPoint, _ cover: Double) {
        sprite.position = point
        glow.position = point
        sprite.opacity = Float(strength * (1 - cover * 0.14))
        glow.opacity = sprite.opacity
        // The halo changes much more slowly than the position.
        let level = Int((cover * 128).rounded())
        guard lastLevel != level else { return }
        lastLevel = level
        let rim = UIColor(SkyDetails.halo(lunar: lunar))
        glow.colors = [
            UIColor(SkyDetails.highlight).withAlphaComponent(lunar ? 0.36 : 0.88).cgColor,
            rim.withAlphaComponent((lunar ? 0.24 : 0.42) * (1 - cover * 0.6)).cgColor,
            rim.withAlphaComponent(lunar ? 0.06 : 0.10).cgColor,
            rim.withAlphaComponent(0).cgColor
        ]
    }
}

struct ScenicStage: UIViewRepresentable {
    @Environment(\.scenicInset) var inset
    let descriptor: AtmosphereDescriptor
    let placement: AtmospherePlacement
    let clock: AmbientActivityClock?
    let rest: CGPoint
    let scroll: ComposerScrollObserver?
    let travel: CGFloat
    let amplitude: CGFloat
    let dark: Bool
    let lunar: Bool
    let stars: Int
    let solid: Bool
    let paused: Bool
    let idle: Bool
    let orbit: ScenicOrbit

    func makeUIView(context: Context) -> ScenicSkyView { ScenicSkyView() }
    func updateUIView(_ view: ScenicSkyView, context: Context) { view.configure(self) }
    static func dismantleUIView(_ view: ScenicSkyView, coordinator: ()) { view.stop() }
}

@MainActor final class ScenicSkyView: UIView {
    private let landscape = ScenicView()
    private let sky = CALayer()
    private let skyFade = CAGradientLayer()
    private let edgeFade = CAGradientLayer()
    private let clouds = [CALayer(), CALayer(), CALayer(), CALayer()]
    private let flock = CAShapeLayer()
    private var stars: [(dot: CALayer, period: Double)] = []
    private var stage: ScenicStage?
    private var driver: ScenicDriver?
    private var lastLight = -1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        addSubview(landscape)
        layer.addSublayer(sky)
        sky.masksToBounds = true
        let solid = CGColor(gray: 0, alpha: 1)
        let clear = UIColor.clear.cgColor
        skyFade.colors = [solid, solid, solid, solid, clear]
        sky.mask = skyFade
        edgeFade.colors = [clear,solid,solid,solid,solid,solid,clear]
        edgeFade.startPoint = CGPoint(x: 0, y: 0.5)
        edgeFade.endPoint = CGPoint(x: 1, y: 0.5)
        for cloud in clouds {
            cloud.contents = SkyDetails.cloud?.cgImage
            sky.addSublayer(cloud)
        }
        flock.fillColor = nil
        flock.lineJoin = .round
        flock.lineCap = .round
        flock.lineWidth = 0.94
        sky.addSublayer(flock)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ next: ScenicStage) {
        let previous = stage
        if previous?.clock !== next.clock { lastLight = -1 }
        stage = next
        // A paused sky has no tick to pick up a header that changed height.
        if previous?.rest != next.rest { setNeedsLayout() }
        if previous?.stars != next.stars || previous?.lunar != next.lunar ||
           previous?.placement != next.placement {
            for star in stars { star.dot.removeFromSuperlayer() }
            stars.removeAll(keepingCapacity: true)
            for index in 0..<next.stars {
                let star = CALayer()
                star.backgroundColor = UIColor(Color(lifeboardHex: index.isMultiple(of: 3)
                    ? SceneHex.starCool : SceneHex.starWarm)).cgColor
                layer.addSublayer(star)
                stars.append((star, 2.2 + noise(index * 13 + 2) * 3.4))
            }
            flock.strokeColor = UIColor(next.lunar ? SkyDetails.highlight : SkyDetails.silhouette).cgColor
            flock.opacity = next.lunar ? 0.46 : 0.76
            flock.isHidden = next.placement.suppressesAmbientDetail
            for (i, cloud) in clouds.enumerated() {
                cloud.opacity = (next.lunar ? 0.08 : 0.24) * (i < 2 ? 1 : 0.72)
            }
            setNeedsLayout()
        }
        schedule()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { setNeedsLayout() }
        schedule()
    }

    func stop() {
        driver?.remove(self)
        driver = nil
    }

    private func schedule() {
        guard window != nil, let stage, !stage.paused else { stop(); return }
        let owner = stage.clock?.scenicDriver ?? driver ?? ScenicDriver(clock: nil)
        if driver !== owner {
            stop()
            driver = owner
        }
        owner.update(self, idle: stage.idle)
    }

    private func noise(_ seed: Int) -> CGFloat {
        let v = sin(Double(seed) * 12.9898) * 43_758.5453
        return v - floor(v)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        #if DEBUG
        ScenicPulse.layout()
        #endif
        guard bounds.width > 0, bounds.height > 0 else { return }
        landscape.bounds = bounds
        edgeFade.frame = bounds
        // Blend the whole wide stage into the daypart bed. Masking the
        // landscape alone leaves two vertical cuts in the cloud layer.
        layer.mask = bounds.width >= 500 ? edgeFade : nil
        sky.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height * 0.24)
        skyFade.frame = sky.bounds
        flock.contentsScale = traitCollection.displayScale
        // Only the small flight corridor needs a new vector path.
        flock.frame = CGRect(x: bounds.width * 0.15, y: sky.bounds.height * 0.42,
                             width: bounds.width * 0.38, height: sky.bounds.height * 0.52)
        for (i, cloud) in clouds.enumerated() {
            cloud.bounds = CGRect(x: 0, y: 0, width: bounds.width,
                                  height: sky.bounds.height * (i < 2 ? 1 : 0.59))
        }
        for (index, star) in stars.enumerated() {
            let d = 0.8 + noise(index * 23 + 3) * 1.4
            star.dot.frame = CGRect(x: noise(index * 41 + 7) * bounds.width,
                                    y: 18 + noise(index * 67 + 19) * bounds.height * 0.40,
                                    width: d, height: d)
            star.dot.cornerRadius = d * 0.5
        }
        tick()
    }

    func tick(at instant: TimeInterval? = nil) {
        guard let stage, window != nil, bounds.width > 1, bounds.height > 1 else { return }
        let time = stage.paused ? 0 : (instant ?? stage.clock?.time ?? CACurrentMediaTime())
        let w = bounds.width, h = bounds.height
        let offset = stage.paused ? 0 : stage.scroll?.sampledParallaxContentOffset ?? 0
        let travel = min(1, max(0, offset / 420)) * stage.travel * stage.placement.idleDriftScale
        let parallax = min(travel, h * 0.02)
        let translation = -parallax * 0.35
        let x = stage.rest.x + sin(time / 10.3) * stage.amplitude
        let y = stage.rest.y + sin(time / 13.7) * stage.amplitude * 0.72 + parallax
        let light = CelestialPlacement.lightSource(for: CGPoint(x: x, y: y), sceneSize: bounds.size, translation: translation)
        landscape.render(ScenicFrame(asset: stage.descriptor.backgroundAsset,
            placement: stage.placement, inset: stage.inset, time: time,
            translation: translation, highQuality: true, disc: light,
            lunar: stage.lunar, dark: stage.dark, responseAge: stage.paused ? -1 : stage.clock?.responseAge(at: time) ?? -1))
        let cover = SkyLight.cover(time)
        #if DEBUG
        ScenicPulse.event("SkyTransactionBegin")
        #endif
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let centre = CGPoint(x: w/2, y: h/2 + translation)
        if landscape.center != centre {
            landscape.center = centre
            sky.position = CGPoint(x: w/2, y: sky.bounds.height/2 + translation)
        }
        let nearWind = SkyLight.wind(time), farWind = SkyLight.wind(time * 0.47 + 330)
        for (i, cloud) in clouds.enumerated() {
            let shift = i < 2 ? nearWind : farWind
            cloud.position = CGPoint(x: (shift + (i.isMultiple(of: 2) ? -0.5 : 0.5)) * w,
                                     y: sky.bounds.height - cloud.bounds.height/2)
        }
        if !flock.isHidden {
            flock.path = SkyDetails.flightPath(time: time, size: sky.bounds.size, origin: flock.frame.origin)
        }
        for (i, star) in stars.enumerated() {
            let light = stage.paused ? 0.72 : 0.52 + 0.46 * sin((time/star.period + Double(i)) * .pi * 2)
            star.dot.opacity = Float(stage.solid ? max(0.58, light) : light)
        }
        stage.orbit.move(to: CGPoint(x: x, y: y), cover: cover)
        CATransaction.commit()
        #if DEBUG
        ScenicPulse.committed()
        #endif
        // Timer and display-link callbacks run outside SwiftUI updates.
        // Only initial/paused layout needs a deferred publication. Never let
        // that work overwrite newer lighting or leak into another window.
        let sample = Int(time * 2)
        guard let clock = stage.clock, lastLight != sample else { return }
        lastLight = sample
        if instant != nil {
            clock.updateLight(cover)
        } else {
            DispatchQueue.main.async { [weak self, weak clock] in
                guard let self, self.window != nil, self.lastLight == sample,
                      self.stage?.clock === clock else { return }
                clock?.updateLight(cover)
            }
        }
    }
}
