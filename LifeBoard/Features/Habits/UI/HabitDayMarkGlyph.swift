import LifeBoardDomain
import SwiftUI

/// One day of a habit, drawn. Every state has its own shape, always, so the
/// mark never depends on colour. (`HabitDayMark` is the stored day it draws.)
struct HabitDayMarkGlyph: View {
    let kind: HabitDayMarkKind
    /// The habit's own colour, for days shown up.
    let tint: Color
    var side: CGFloat = 20

    var body: some View {
        mark
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }

    private var thin: CGFloat { max(1, side * 0.06) }
    private var bold: CGFloat { max(1.5, side * 0.12) }

    @ViewBuilder
    private var mark: some View {
        switch kind {
        case .done:
            Circle().fill(tint)
                .overlay { Circle().strokeBorder(Color.lifeboard.textPrimary, lineWidth: thin) }
        case .small:
            ZStack {
                Circle().strokeBorder(Color.lifeboard.textPrimary, lineWidth: thin * 1.5)
                Circle().fill(tint).scaleEffect(0.56)
            }
        case .covered:
            Rectangle()
                .strokeBorder(Color.lifeboard.textPrimary, lineWidth: thin * 1.5)
                .rotationEffect(.degrees(45))
                .scaleEffect(0.66)
        case .dayOff:
            Capsule()
                .fill(Color.lifeboard.textSecondary)
                .frame(width: side * 0.5, height: bold)
        case .openToday:
            Circle().strokeBorder(
                Color.lifeboard.textPrimary,
                style: StrokeStyle(lineWidth: bold, dash: [side * 0.2, side * 0.12])
            )
        case .notLogged:
            Circle().strokeBorder(Color.lifeboard.textSecondary, lineWidth: thin)
        case .future:
            Circle()
                .fill(Color.lifeboard.textTertiary)
                .frame(width: max(2, side * 0.18), height: max(2, side * 0.18))
        case .notStarted:
            // The habit was not there yet, so there is nothing to show.
            Color.clear
        }
    }
}

/// The marks and their words, wherever days are drawn.
struct HabitDayMarkLegend: View {
    @Environment(\.dynamicTypeSize) private var size
    let kinds: [HabitDayMarkKind]
    let tint: Color

    var body: some View {
        LazyVGrid(
            columns: [GridItem(size.isAccessibilitySize ? .flexible() : .adaptive(minimum: 104), spacing: 8, alignment: .leading)],
            alignment: .leading, spacing: 8
        ) {
            ForEach(kinds, id: \.self) { kind in
                HStack(spacing: 8) {
                    HabitDayMarkGlyph(kind: kind, tint: tint, side: 14)
                    Text(kind.title)
                        .lifeboardFont(.meta)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The streak's line behind a mark, reaching the neighbours it joins.
struct HabitDayLineShape: View {
    let line: HabitDayLine
    let tint: Color

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(tint).scaleEffect(x: line.leading ? 1 : 0, y: 1, anchor: .trailing)
            Rectangle().fill(tint).scaleEffect(x: line.trailing ? 1 : 0, y: 1, anchor: .leading)
        }
        .frame(height: 2)
        .lifeBoardMotion(.localState, value: line)
        .accessibilityHidden(true)
    }
}
