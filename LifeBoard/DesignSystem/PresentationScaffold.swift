import SwiftUI

/// Canonical wrapper for LifeBoard-owned sheets and covers. Apple-owned
/// controllers remain native and are intentionally exempt.
public struct PresentationScaffold<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.lifeBoardAtmosphereSnapshot) private var sky
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    public let mode: ScreenMode
    public let readableWidth: CGFloat?
    private let content: Content
    @Environment(\.lifeboardLayoutClass) private var presenterLayoutClass

    public init(
        mode: ScreenMode,
        readableWidth: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.mode = mode
        self.readableWidth = readableWidth
        self.content = content()
    }

    public var body: some View {
        ScreenScaffold(
            mode: mode,
            placement: .focusedPresentation,
            bottomClearance: mode == .editor ? 8 : 0,
            readableWidth: readableWidth
        ) {
            content
                .scrollDismissesKeyboard(.interactively)
        }
        // A form sheet is narrower than the window that presents it; it
        // re-derives its own layout class instead of inheriting the window's.
        .lifeboardLiveLayoutEnvironment(initial: presenterLayoutClass)
        .presentationBackground {
            if mode == .critical || reduceTransparency || contrast == .increased || typeSize.isAccessibilitySize
                || VisualAppearanceFixture.active?.usesReducedTransparency == true {
                Color.lifeboard(.bgElevated)
            } else {
                // A sheet carries reading surfaces and its own floating controls.
                // Tint the semantic canvas without adding another pane of glass.
                Color.lifeboard(.bgElevated).opacity(0.82)
                    .overlay {
                        let canvas = Color.lifeboard(.bgElevated)
                        let light = DaypartTokens.appearancePalette(for: sky.semanticDaypart, colorScheme: scheme)
                        LinearGradient(stops: [
                            .init(color: light.color(for: .celestialCore).opacity(0.14), location: 0),
                            .init(color: canvas.opacity(0.72), location: 0.34),
                            .init(color: canvas.opacity(0.92), location: 0.80),
                            .init(color: canvas.opacity(0.76), location: 1)
                        ], startPoint: .topTrailing, endPoint: .bottomLeading)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .presentationCornerRadius(mode == .critical ? 24 : 30)
        .presentationDragIndicator(mode == .critical ? .hidden : .visible)
    }
}
