import LifeBoardDomain
import SwiftUI

/// A day in the board, a strip or the graph: the shared mark in its cell.
struct HabitBoardCellView: View {
    let cell: HabitBoardCell
    let family: HabitColorFamily
    let mode: HabitBoardStripMode
    var cellSizeOverride: CGFloat?
    var cellWidthOverride: CGFloat?
    var cellHeightOverride: CGFloat?
    /// Today reached the small version, not the whole target.
    var isSmall = false
    var line: HabitDayLine = .none

    @Environment(\.colorScheme) private var colorScheme

    private var width: CGFloat { cellWidthOverride ?? cellSizeOverride ?? mode.cellSize }
    private var height: CGFloat { cellHeightOverride ?? cellSizeOverride ?? mode.cellSize }

    /// Small strips have no room for air around the mark; the board does.
    private var glyphSide: CGFloat {
        let side = min(width, height)
        return mode == .board ? min(side * 0.6, 28) : side * 0.8
    }

    private var tint: Color {
        guard case .done(let depth) = cell.state else { return HabitEverydayPalette.familyPreview(family) }
        return HabitEverydayPalette.depthColor(for: family, depth: depth, colorScheme: colorScheme)
    }

    var body: some View {
        ZStack {
            HabitDayLineShape(line: line, tint: HabitEverydayPalette.familyPreview(family))
            HabitDayMarkGlyph(kind: cell.markKind(isSmall: isSmall), tint: tint, side: glyphSide)
        }
        .frame(width: width, height: height)
        .overlay {
            if cell.isToday, mode != .homeList {
                RoundedRectangle(cornerRadius: mode.cornerRadius, style: .continuous)
                    .stroke(HabitEverydayPalette.todayStroke(colorScheme: colorScheme), lineWidth: 1.2)
            }
        }
        // Check-ins settle in: the family colour deepens rather than snapping.
        .lifeBoardMotion(.localState, value: cell.state)
    }
}

/// One habit's week on the board, with the streak's line through its marks.
struct HabitBoardMatrixRowView: View {
    let row: HabitBoardRowPresentation
    let layoutMetrics: HabitBoardLayoutMetrics
    var isSmallToday = false

    private var kinds: [HabitDayMarkKind] {
        row.cells.map { $0.markKind(isSmall: $0.isToday && isSmallToday) }
    }

    var body: some View {
        let kinds = kinds
        let lines = HabitDayLine.lines(through: kinds)
        HStack(spacing: layoutMetrics.cellGap) {
            ForEach(Array(row.cells.enumerated()), id: \.element.date) { index, cell in
                HabitBoardCellView(
                    cell: cell,
                    family: row.colorFamily,
                    mode: .board,
                    cellWidthOverride: layoutMetrics.dayColumnWidth,
                    cellHeightOverride: layoutMetrics.cellHeight,
                    isSmall: cell.isToday && isSmallToday,
                    line: lines[index]
                )
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier(HabitBoardAccessibilityID.dayCell(row.habitID, date: cell.date))
                .accessibilityLabel("\(row.title), \(cell.date.formatted(date: .complete, time: .omitted))")
                .accessibilityValue(kinds[index].accessibilityText)
            }
        }
        .frame(height: layoutMetrics.rowHeight, alignment: .center)
    }
}

/// The marks and what they mean, under the board.
struct HabitBoardLegend: View {
    @Environment(\.colorScheme) private var colorScheme

    private static let kinds: [HabitDayMarkKind] = [
        .done, .small, .covered, .dayOff, .openToday, .notLogged, .future
    ]

    private var tint: Color { HabitEverydayPalette.familyPreview(.green) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Streak")
                    .font(.lifeboard(.caption1).weight(.semibold))
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    ForEach([2, 3, 4, 6, 8], id: \.self) { depth in
                        Circle()
                            .fill(HabitEverydayPalette.depthColor(for: .green, depth: depth, colorScheme: colorScheme))
                            .frame(width: 12, height: 12)
                    }
                }
                Text("Short → long")
                    .font(.lifeboard(.caption2))
                    .lineLimit(1)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(Self.kinds, id: \.self) { kind in
                    HStack(spacing: 8) {
                        HabitDayMarkGlyph(kind: kind, tint: tint, side: 14)
                        Text(kind.title)
                            .font(.lifeboard(.caption2))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .foregroundStyle(Color.lifeboard.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Legend. Darker means a longer streak.")
    }
}
