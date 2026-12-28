import SwiftUI

/// The landscape belongs to the window. Cards only measure their native content.
struct HomeTileSurface: ViewModifier {
    let style: HomeCardPresentationStyle
    let palette: DaypartPalette
    @Environment(\.homeCardGeometryRecorder) private var recorder

    func body(content: Content) -> some View {
        content
            .foregroundStyle(palette.color(for: .foreground))
            .tint(palette.color(for: .foreground))
            .frame(maxWidth: .infinity, minHeight: style.minimumHeight, alignment: .topLeading)
            .background {
                if let recorder {
                    GeometryReader { proxy in
                        let _ = recorder.content = CGRect(origin: .zero, size: proxy.size)
                        Color.clear
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 24))
            .lifeBoardWidgetGlass(cornerRadius: 24, palette: palette, homeTile: true)
    }
}
