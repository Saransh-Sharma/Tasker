import SwiftUI

/// Which ends of the scrolled lens bar have more behind them.
struct JournalLensBarFade: Equatable {
    var leading: Bool
    var trailing: Bool

    init(leading: Bool, trailing: Bool) {
        self.leading = leading
        self.trailing = trailing
    }

    init(offset: CGFloat, visibleWidth: CGFloat, contentWidth: CGFloat) {
        leading = offset > 1
        trailing = offset + visibleWidth < contentWidth - 1
    }
}

/// The journal's five lenses as whole words. When they do not fit, the bar
/// scrolls and fades at the end that has more, so a cut word reads as "more
/// this way" rather than as a broken label.
struct JournalLensBar: View {
    @Binding var selection: JournalStore.Section
    @State private var fade = JournalLensBarFade(leading: false, trailing: true)

    private static let fadeWidth: CGFloat = 24

    var body: some View {
        // `LensPicker` scrolls by itself; this only decides about the fade.
        ViewThatFits(in: .horizontal) {
            picker
            picker
                .onScrollGeometryChange(for: JournalLensBarFade.self) { geometry in
                    JournalLensBarFade(
                        offset: geometry.contentOffset.x,
                        visibleWidth: geometry.containerSize.width,
                        contentWidth: geometry.contentSize.width
                    )
                } action: { _, updated in
                    fade = updated
                }
                .mask {
                    HStack(spacing: 0) {
                        edge(isFaded: fade.leading, from: .leading, to: .trailing)
                        Rectangle()
                        edge(isFaded: fade.trailing, from: .trailing, to: .leading)
                    }
                }
                .lifeBoardMotion(.localState, value: fade)
        }
    }

    private var picker: some View {
        LensPicker(
            "Journal section",
            selection: $selection,
            values: JournalStore.Section.allCases,
            identifierPrefix: "journal.section",
            title: \.title,
            identifier: \.rawValue
        )
    }

    private func edge(isFaded: Bool, from: UnitPoint, to: UnitPoint) -> some View {
        LinearGradient(
            colors: [Color.primary.opacity(isFaded ? 0 : 1), Color.primary],
            startPoint: from,
            endPoint: to
        )
        .frame(width: Self.fadeWidth)
    }
}
