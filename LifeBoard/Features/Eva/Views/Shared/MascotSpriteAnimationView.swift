import Combine
import SwiftUI

#if canImport(UIKit)
struct MascotSpriteAnimationView: View {
    let persona: AssistantMascotPersona
    let animation: MascotAnimation
    let animate: Bool

    @State private var frames: [CGImage] = []
    @State private var visible = true
    @Environment(\.scenePhase) private var phase
    @Environment(\.lifeBoardRootActivity) private var activity
    @Environment(\.ambientActivityClock) private var sceneClock
    @Environment(PresentationPreferences.self) private var preferences: PresentationPreferences?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var powerRevision = 0

    private var interval: Double {
        _ = powerRevision
        return ProcessInfo.processInfo.isLowPowerModeEnabled || sceneClock?.streaming == true ? 0.26 : 0.13
    }

    private var animated: Bool {
        _ = powerRevision
        return animate && AmbientRenderingPolicy.resolve(
            requestedTier: preferences?.renderingTier ?? .ambient2D,
            comfortProfile: preferences?.comfortProfile ?? .balanced,
            reduceMotion: reduceMotion
        ).allowsIdleMotion
    }

    var body: some View {
        let playing = animated && visible && phase == .active && activity.performsContinuousWork
            && sceneClock?.isCovered != true && !HomeReferenceClock.freezesArtwork && frames.count > 1
        Group {
            if let first = frames.first {
                MascotFrames(images: frames, interval: playing ? interval : nil)
                    .aspectRatio(CGFloat(first.width) / CGFloat(first.height), contentMode: .fit)
                    .allowsHitTesting(false)
            } else {
                Image(systemName: "sparkles")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color.lifeboard(.accentPrimary))
            }
        }
        .modifier(VisualTimelineRegistration(isActive: playing))
        .onScrollVisibilityChange(threshold: 0.001) { visible = $0 }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in powerRevision &+= 1 }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in powerRevision &+= 1 }
        .task(id: "\(persona.id.rawValue)-\(animation.rawValue)") {
            let decoded = await MascotSpriteFrameSource.shared.frames(persona: persona, animation: animation)
            guard !Task.isCancelled else { return }
            frames = (0..<animation.frameCount).compactMap { decoded[$0]?.cgImage }
        }
    }
}

/// Keep the authored stop-motion rhythm. Only Core Animation advances frames.
private struct MascotFrames: UIViewRepresentable {
    let images: [CGImage]
    let interval: Double?

    private static let animationKey = "pose"

    final class Player: UIView {
        var first: CGImage?
        var interval: Double?
    }

    func makeUIView(context: Context) -> Player {
        let player = Player()
        player.layer.contentsGravity = .resizeAspect
        player.layer.magnificationFilter = .nearest
        player.layer.minificationFilter = .nearest
        player.isUserInteractionEnabled = false
        return player
    }

    func updateUIView(_ view: Player, context: Context) {
        guard view.first !== images.first || view.interval != interval else { return }
        view.first = images.first
        view.interval = interval
        view.layer.removeAnimation(forKey: Self.animationKey)
        view.layer.contents = images.first
        guard let interval else { return }
        let poses = CAKeyframeAnimation(keyPath: "contents")
        poses.values = images
        poses.calculationMode = .discrete
        poses.duration = interval * Double(images.count)
        poses.repeatCount = .infinity
        view.layer.add(poses, forKey: Self.animationKey)
    }

    static func dismantleUIView(_ view: Player, coordinator: ()) {
        view.layer.removeAnimation(forKey: Self.animationKey)
        view.layer.contents = nil
    }
}

@MainActor
final class MascotSpriteFrameSource {
    static let shared = MascotSpriteFrameSource()

    struct CacheCounts: Equatable {
        let sheets: Int
        let frames: Int
    }

    nonisolated static let sheetPixelWidth = 1536
    nonisolated static let sheetPixelHeight = 1872
    nonisolated static let columns = 8
    nonisolated static let rows = 9
    nonisolated static let cellWidth = 192
    nonisolated static let cellHeight = 208

    private let decoder = MascotSpriteFrameDecoder()
    private var observers: [NSObjectProtocol] = []

    private init(notificationCenter: NotificationCenter = .default) {
        observers.append(
            notificationCenter.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    await self?.clearCaches(reason: "memory_warning")
                }
            }
        )
        observers.append(
            notificationCenter.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    await self?.clearCaches(reason: "app_backgrounded")
                }
            }
        )
    }

    deinit {
        MainActor.assumeIsolated {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
        }
    }

    func frame(persona: AssistantMascotPersona, animation: MascotAnimation, index: Int) async -> UIImage? {
        let clampedIndex = max(0, min(index, animation.frameCount - 1))
        return await frames(persona: persona, animation: animation, indices: [clampedIndex])[clampedIndex]
    }

    func frames(persona: AssistantMascotPersona, animation: MascotAnimation) async -> [Int: UIImage] {
        await frames(persona: persona, animation: animation, indices: Array(0..<animation.frameCount))
    }

    private func frames(
        persona: AssistantMascotPersona,
        animation: MascotAnimation,
        indices: [Int]
    ) async -> [Int: UIImage] {
        guard let url = spritesheetURL(for: persona) else { return [:] }
        let decoded = await decoder.frames(
            personaID: persona.id,
            animation: animation,
            indices: indices,
            spritesheetURL: url
        )
        return decoded.mapValues { frame in
            UIImage(cgImage: frame.image, scale: 1, orientation: .up)
        }
    }

    func metadataURL(for persona: AssistantMascotPersona) -> URL? {
        guard let folder = persona.resourceFolderName else { return nil }
        return Bundle.main.url(forResource: "pet", withExtension: "json", subdirectory: "MascotSprites/\(folder)")
            ?? Bundle.main.url(forResource: "pet", withExtension: "json", subdirectory: "LLM/MascotSprites/\(folder)")
    }

    func spritesheetURL(for persona: AssistantMascotPersona) -> URL? {
        guard let folder = persona.resourceFolderName else { return nil }
        return Bundle.main.url(forResource: "spritesheet", withExtension: "webp", subdirectory: "MascotSprites/\(folder)")
            ?? Bundle.main.url(forResource: "spritesheet", withExtension: "webp", subdirectory: "LLM/MascotSprites/\(folder)")
    }

    func clearCaches(reason: String) async {
        let previousCounts = await decoder.clearCaches()
        MemoryDiagnostics.checkpoint(
            event: "mascot_sprite_cache_cleared",
            message: "Cleared decoded mascot sprite caches",
            fields: ["reason": reason],
            counts: [
                "previous_sheet_count": previousCounts.sheets,
                "previous_frame_count": previousCounts.frames
            ]
        )
    }

    func cacheCounts() async -> CacheCounts {
        await decoder.cacheCounts()
    }
}

private struct MascotSpriteDecodedFrame: @unchecked Sendable {
    let image: CGImage
}

private actor MascotSpriteFrameDecoder {
    private var sheetCache: [AssistantMascotID: MascotSpriteDecodedFrame] = [:]
    private var frameCache: [String: MascotSpriteDecodedFrame] = [:]

    func frames(
        personaID: AssistantMascotID,
        animation: MascotAnimation,
        indices: [Int],
        spritesheetURL: URL
    ) -> [Int: MascotSpriteDecodedFrame] {
        guard let sheet = sheet(personaID: personaID, url: spritesheetURL) else { return [:] }
        var result: [Int: MascotSpriteDecodedFrame] = [:]
        for rawIndex in indices {
            let clampedIndex = max(0, min(rawIndex, animation.frameCount - 1))
            let cacheKey = "\(personaID.rawValue)-\(animation.rawValue)-\(clampedIndex)"
            if let cached = frameCache[cacheKey] {
                result[clampedIndex] = cached
                continue
            }
            let rect = CGRect(
                x: clampedIndex * MascotSpriteFrameSource.cellWidth,
                y: animation.rowIndex * MascotSpriteFrameSource.cellHeight,
                width: MascotSpriteFrameSource.cellWidth,
                height: MascotSpriteFrameSource.cellHeight
            )
            guard let cropped = sheet.image.cropping(to: rect) else { continue }
            let decoded = MascotSpriteDecodedFrame(image: cropped)
            frameCache[cacheKey] = decoded
            result[clampedIndex] = decoded
        }
        return result
    }

    func clearCaches() -> MascotSpriteFrameSource.CacheCounts {
        let previousCounts = cacheCounts()
        sheetCache.removeAll()
        frameCache.removeAll()
        return previousCounts
    }

    func cacheCounts() -> MascotSpriteFrameSource.CacheCounts {
        MascotSpriteFrameSource.CacheCounts(sheets: sheetCache.count, frames: frameCache.count)
    }

    private func sheet(personaID: AssistantMascotID, url: URL) -> MascotSpriteDecodedFrame? {
        if let cached = sheetCache[personaID] {
            return cached
        }
        guard let data = try? Data(contentsOf: url),
              let image = UIImage(data: data)?.cgImage else {
            return nil
        }
        let decoded = MascotSpriteDecodedFrame(image: image)
        sheetCache[personaID] = decoded
        return decoded
    }
}
#else
struct MascotSpriteAnimationView: View {
    let persona: AssistantMascotPersona
    let animation: MascotAnimation
    let animate: Bool

    var body: some View {
        Image(systemName: "sparkles")
            .resizable()
            .scaledToFit()
    }
}
#endif
