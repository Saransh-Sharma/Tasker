import LifeBoardDomain
import SwiftUI

enum HabitDetailCalendarLayoutMetrics {
    static let columnCount = 7
    static let cellSpacing: CGFloat = 0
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

/// The calendar, a month at a time. Tapping a day offers its answers.
struct HabitCalendarSection: View {
    let row: HabitLibraryRow
    let months: [HabitMonthPage]
    let isSaving: Bool
    let options: (HabitDetailDayCell) -> [HabitDayOption]
    let onPick: (HabitDayOption, HabitDetailDayCell) -> Void

    @State private var month: Date?
    @State private var width: CGFloat = 0

    private var side: CGFloat { HabitDetailCalendarLayoutMetrics.cellSide(for: width) }

    var body: some View {
        if let page = months.showing(month) {
            VStack(alignment: .leading, spacing: 8) {
                header(page)
                // Scrolls only where seven 44-point days do not fit.
                ScrollView(.horizontal, showsIndicators: false) {
                    grid(page).frame(minWidth: width)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .accessibilityIdentifier(HabitDetailAccessibilityID.grid)
            }
        }
    }

    private func header(_ page: HabitMonthPage) -> some View {
        HStack(spacing: 8) {
            Text(page.title)
                .lifeboardFont(.headline)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("habitDetail.month")
            Spacer(minLength: 8)
            turn(-1, symbol: "chevron.left", label: "Previous month", identifier: "habitDetail.month.previous")
            turn(1, symbol: "chevron.right", label: "Next month", identifier: "habitDetail.month.next")
        }
    }

    private func turn(_ offset: Int, symbol: String, label: LocalizedStringKey, identifier: String) -> some View {
        let target = months.month(offset, from: month)
        return Button {
            Haptic.pick.play()
            month = target
        } label: {
            Image(systemName: symbol)
                .lifeboardFont(.headline)
                .foregroundStyle(target == nil ? Color.lifeboard(.textTertiary) : Color.lifeboard(.textPrimary))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(target == nil)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func grid(_ page: HabitMonthPage) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: HabitDetailCalendarLayoutMetrics.cellSpacing) {
                ForEach(page.weekdays.indices, id: \.self) { index in
                    Text(page.weekdays[index])
                        .lifeboardFont(.meta)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .frame(width: side)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityHidden(true)
            ForEach(Array(stride(from: 0, to: page.leadingBlanks + page.days.count, by: 7)), id: \.self) { start in
                HStack(spacing: HabitDetailCalendarLayoutMetrics.cellSpacing) {
                    ForEach(start..<(start + 7), id: \.self) { slot in
                        place(slot - page.leadingBlanks, on: page)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func place(_ index: Int, on page: HabitMonthPage) -> some View {
        if page.days.indices.contains(index) {
            day(page.days[index])
        } else {
            Color.clear.frame(width: side, height: side)
        }
    }

    @ViewBuilder
    private func day(_ day: HabitMonthPage.Day) -> some View {
        if let cell = day.cell {
            HabitCalendarDayMenu(
                row: row, cell: cell, side: side, isSaving: isSaving,
                options: cell.cell.isInteractive ? options(cell.cell) : [],
                onPick: { onPick($0, cell.cell) }
            )
        } else {
            HabitCalendarDayFace(
                number: String(day.number), mark: day.mark, line: .none, isToday: false,
                tint: Color.lifeboard(.textTertiary), lineTint: .clear, side: side
            )
            .accessibilityHidden(true)
        }
    }
}

private struct HabitCalendarDayMenu: View {
    let row: HabitLibraryRow
    let cell: HabitDetailCalendarCellViewState
    let side: CGFloat
    let isSaving: Bool
    let options: [HabitDayOption]
    let onPick: (HabitDayOption) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Menu {
            ForEach(options) { option in
                Button {
                    onPick(option)
                } label: {
                    Label(
                        option.title(for: row.kind),
                        systemImage: option.isCurrent(state: cell.cell.state, mark: cell.mark) ? "checkmark" : option.symbol
                    )
                }
            }
        } label: {
            HabitCalendarDayFace(
                number: cell.dayNumber, mark: cell.mark, line: cell.line, isToday: cell.cell.isToday,
                tint: tint, lineTint: HabitEverydayPalette.familyPreview(colorFamily), side: side
            )
        }
        .buttonStyle(.plain)
        .disabled(options.isEmpty || isSaving)
        .accessibilityLabel("\(row.title), \(cell.accessibilityLabel)")
        .accessibilityValue(cell.accessibilityValue)
        .accessibilityHint(cell.accessibilityHint)
        .accessibilityIdentifier(cell.accessibilityIdentifier)
    }

    private var colorFamily: HabitColorFamily {
        HabitColorFamily.family(for: row.colorHex, fallback: row.kind == .positive ? .green : .coral)
    }

    private var tint: Color {
        HabitEverydayPalette.depthColor(for: colorFamily, depth: max(1, min(cell.streakDepth ?? 1, 8)), colorScheme: colorScheme)
    }
}

private struct HabitCalendarDayFace: View {
    let number: String
    let mark: HabitDayMarkKind
    let line: HabitDayLine
    let isToday: Bool
    let tint: Color
    let lineTint: Color
    let side: CGFloat

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                HabitDayLineShape(line: line, tint: lineTint)
                HabitDayMarkGlyph(kind: mark, tint: tint, side: 20)
            }
            Text(verbatim: number)
                .lifeboardFont(.caption2)
                .fontWeight(isToday ? .semibold : .regular)
                .monospacedDigit()
                .foregroundStyle(isToday ? Color.lifeboard(.textPrimary) : Color.lifeboard(.textSecondary))
        }
        // A seventh of a phone is all a day has. VoiceOver reads the date.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(width: side, height: side)
        .overlay {
            if isToday {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.lifeboard(.accentPrimary), lineWidth: 1.5)
            }
        }
        .contentShape(Rectangle())
    }
}
