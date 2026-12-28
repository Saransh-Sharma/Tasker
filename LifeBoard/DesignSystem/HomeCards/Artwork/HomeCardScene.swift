import SwiftUI

/// Ambient paint fills an existing surface and never participates in its sizing.
struct HomeCardScene: View {
    let style: HomeCardPresentationStyle
    var assetName: String? = nil
    @Environment(\.layoutDirection) private var direction
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.homeCardGeometryRecorder) private var recorder
    @State private var loaded: UIImage?
    @State private var loadedKey: String?

    private var dark: Bool { colorScheme == .dark }
    private var key: String { HomeSceneImageCache.shared.key(kind: style.kind, dark: dark, assetName: assetName) }
    private var visible: Bool { !dynamicTypeSize.isAccessibilitySize && !reduceTransparency && contrast != .increased }

    var body: some View {
        GeometryReader { geometry in
            let image = recorder?.preparedScene ?? HomeSceneImageCache.shared.cached(kind: style.kind, dark: dark, assetName: assetName) ?? (loadedKey == key ? loaded : nil)
            let _ = record(geometry.size)
            if visible, let image {
                let size = geometry.size
                let panorama = assetName != nil
                let narrow = size.height > size.width * 1.22
                // Keep the desk, grounding shadow and tallest object in frame.
                // The panoramic renders already include a clear leading margin.
                let width = min(size.width, size.height * (panorama ? 2.8 : 1.10))
                let height = min(size.height, width * (panorama ? 0.36 : 1.08))
                let strength = panorama ? 0.98 : (narrow ? 0.74 : 0.98)
                // Preserve the object group instead of discarding most of a
                // square illustration in a tall task queue. No layout feedback.
                LitArtwork(image: image, key: key)
                    .scaleEffect(x: direction == .rightToLeft ? -1 : 1, y: 1)
                    .frame(width: width, height: height, alignment: .trailing)
                    .clipped()
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(panorama ? 0.30 : 0.13), location: 0.19),
                            .init(color: .black.opacity(panorama ? 1 : 0.86), location: 0.52),
                            .init(color: .black, location: 0.90),
                            .init(color: .black.opacity(0.74), location: 1)
                        ], startPoint: .leading, endPoint: .trailing)
                    }
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.12),
                            .init(color: .black, location: 0.84),
                            .init(color: .clear, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    .opacity(strength * (dynamicTypeSize >= .xxLarge ? 0.62 : 1))
                    .frame(width: size.width, height: size.height, alignment: .bottomTrailing)
            }
        }
        .task(id: visible ? key : "hidden") {
            guard visible else { loaded = nil; loadedKey = nil; return }
            let requestedKey = key
            let image = await HomeSceneImageCache.shared.load(kind: style.kind, dark: dark, assetName: assetName)
            guard !Task.isCancelled else { return }
            loaded = image
            loadedKey = requestedKey
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func record(_ size: CGSize) {
        recorder?.content = CGRect(origin: .zero, size: size)
        recorder?.scene = CGRect(origin: .zero, size: size)
    }
}

/// Sampled by the background only. The corresponding shade is a separate
/// Cycles render from the same camera, with the key light occluded.
struct LitArtwork: View {
    let image: UIImage
    let key: String
    @Environment(\.ambientActivityClock) private var clock
    @Environment(\.lifeBoardRootActivity) private var activity
    @State private var response: UIImage?
    @State private var currentKey: String?
    @State private var visible = true

    var body: some View {
        let load = clock != nil && activity.performsContinuousWork && visible
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .overlay {
                if load, currentKey == key, let response {
                    ArtworkShade(response: response)
                }
            }
            .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
            .task(id: load ? key : nil) {
                guard load else { response = nil; currentKey = nil; return }
                let shade = await HomeSceneImageCache.shared.response(key)
                guard !Task.isCancelled else { return }
                currentKey = key
                response = shade
            }
    }
}

/// A change to the sky never restarts an image request or rebuilds its masks.
private struct ArtworkShade: View {
    let response: UIImage
    @Environment(\.ambientActivityClock) private var clock

    var body: some View {
        Image(uiImage: response)
            .resizable()
            .opacity((clock?.cover ?? 0) * 0.78)
    }
}
