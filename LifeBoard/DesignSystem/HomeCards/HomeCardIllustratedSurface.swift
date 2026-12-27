import SwiftUI

/// Native content determines height; ambient artwork shares its background.
struct HomeCardIllustratedSurface: ViewModifier {
    let style: HomeCardPresentationStyle
    let palette: DaypartPalette
    var showsScene = true

    func body(content: Content) -> some View {
        content
            .foregroundStyle(palette.color(for: .foreground))
            .tint(palette.color(for: .foreground))
            .frame(maxWidth: .infinity, minHeight: style.minimumHeight, alignment: .topLeading)
            .background {
                if showsScene { HomeCardScene(style: style) }
            }
            .clipShape(.rect(cornerRadius: 24))
            .lifeBoardWidgetGlass(cornerRadius: 24, palette: palette)
    }
}
