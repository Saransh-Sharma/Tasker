import SwiftUI

private enum HabitCalendarMetrics {
    static let columnCount = 7
    static let cellSpacing: CGFloat = 3
    static let minimumCellSide: CGFloat = 44
    static let maximumCellSide: CGFloat = 52

    static func cellSide(for availableWidth: CGFloat) -> CGFloat {
        let requiredSpacing = CGFloat(columnCount - 1) * cellSpacing
        let cellWidth = (availableWidth - requiredSpacing) / CGFloat(columnCount)
        return min(maximumCellSide, max(minimumCellSide, floor(cellWidth)))
    }

    static func requiredWidth(for availableWidth: CGFloat) -> CGFloat {
        let side = cellSide(for: availableWidth)
        return (side * CGFloat(columnCount)) + (CGFloat(columnCount - 1) * cellSpacing)
    }
}

enum HabitDetailCalendarLayoutMetrics {
    static let columnCount = HabitCalendarMetrics.columnCount
    static let cellSpacing = HabitCalendarMetrics.cellSpacing
    static let minimumCellSide = HabitCalendarMetrics.minimumCellSide
    static let maximumCellSide = HabitCalendarMetrics.maximumCellSide

    static func cellSide(for availableWidth: CGFloat) -> CGFloat {
        HabitCalendarMetrics.cellSide(for: availableWidth)
    }

    static func requiredWidth(for availableWidth: CGFloat) -> CGFloat {
        HabitCalendarMetrics.requiredWidth(for: availableWidth)
    }
}

struct HabitCalendarSection: View {
    let row: HabitLibraryRow
    let viewState: HabitDetailCalendarViewState
    let helperText: String
    let isLoading: Bool
    let isSaving: Bool
    let onTapDay: (HabitDetailDayCell) -> Void

    @Environment(\.lifeboardLayoutClass) private var layoutClass
    @Environment(\.lifeboardTokens) private var tokens
    private var spacing: SemanticSpacingTokens { tokens.spacing }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing.s12) {
            Text(helperText)
                .font(.lifeboard(.callout))
                .foregroundStyle(Color.lifeboard.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(HabitDetailAccessibilityID.helperText)

            GeometryReader { proxy in
                let availableWidth = max(proxy.size.width, HabitCalendarMetrics.requiredWidth(for: 0))
                let gridWidth = HabitCalendarMetrics.requiredWidth(for: availableWidth)
                let cellSide = HabitCalendarMetrics.cellSide(for: availableWidth)

                VStack(alignment: .leading, spacing: spacing.s8) {
                    weekdayHeader(cellSide: cellSide)

                    ScrollView(.horizontal, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: spacing.s8) {
                            ForEach(viewState.weeks) { week in
                                VStack(alignment: .leading, spacing: spacing.s4) {
                                    if let monthLabel = week.monthLabel {
                                        Text(monthLabel)
                                            .font(.lifeboard(.callout).weight(.semibold))
                                            .foregroundStyle(Color.lifeboard.textSecondary)
                                    }

                                    HStack(spacing: HabitCalendarMetrics.cellSpacing) {
                                        ForEach(week.cells) { cell in
                                            HabitCalendarDayCell(row: row, cell: cell, side: cellSide, isSaving: isSaving) {
                                                onTapDay(cell.cell)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .frame(width: gridWidth, alignment: .leading)
                    }
                    .accessibilityIdentifier(HabitDetailAccessibilityID.grid)
                }
            }
            .frame(height: gridHeight)

            if isLoading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading…")
                        .font(.lifeboard(.callout))
                        .foregroundStyle(Color.lifeboard.textSecondary)
                }
            }
        }
        .padding(2)
    }

    private var gridHeight: CGFloat {
        let weekCount = max(viewState.weeks.count, 1)
        let monthLabelCount = viewState.weeks.reduce(0) { $0 + ($1.monthLabel == nil ? 0 : 1) }
        return 20 + spacing.s8 + (CGFloat(weekCount) * HabitCalendarMetrics.maximumCellSide) + (CGFloat(max(weekCount - 1, 0)) * spacing.s8) + (CGFloat(monthLabelCount) * (22 + spacing.s4))
    }

    private func weekdayHeader(cellSide: CGFloat) -> some View {
        HStack(spacing: HabitCalendarMetrics.cellSpacing) {
            ForEach(Array(Calendar.current.veryShortWeekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.lifeboard(.meta).weight(.semibold))
                    .foregroundStyle(Color.lifeboard.textSecondary)
                    .frame(width: cellSide, alignment: .center)
            }
        }
    }
}

private struct HabitCalendarDayCell: View {
    let row: HabitLibraryRow
    let cell: HabitDetailCalendarCellViewState
    let side: CGFloat
    let isSaving: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    HabitDayLineShape(line: cell.line, tint: HabitEverydayPalette.familyPreview(colorFamily))
                    HabitDayMarkGlyph(kind: cell.mark, tint: tint, side: 20)
                }
                Text(cell.dayNumber)
                    .lifeboardFont(.caption2)
                    .fontWeight(cell.cell.isToday ? .semibold : .regular)
                    .monospacedDigit()
                    .foregroundStyle(cell.cell.isToday ? Color.lifeboard.textPrimary : Color.lifeboard.textSecondary)
            }
            // A seventh of a phone is all a day has. VoiceOver reads the date.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(width: side, height: side)
            .overlay {
                if cell.cell.isToday {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.lifeboard.accentPrimary, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!cell.cell.isInteractive || isSaving)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(cell.accessibilityIdentifier)
        .accessibilityLabel("\(row.title), \(cell.accessibilityLabel)")
        .accessibilityValue(cell.accessibilityValue)
        .accessibilityHint(cell.accessibilityHint)
        .accessibilityAddTraits(cell.cell.isInteractive ? .isButton : .isStaticText)
    }

    private var colorFamily: HabitColorFamily {
        HabitColorFamily.family(for: row.colorHex, fallback: row.kind == .positive ? .green : .coral)
    }

    private var tint: Color {
        HabitEverydayPalette.depthColor(for: colorFamily, depth: max(1, min(cell.streakDepth ?? 1, 8)), colorScheme: colorScheme)
    }
}
