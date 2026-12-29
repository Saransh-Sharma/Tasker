import SwiftUI

/// The board's column arithmetic. Pure, so the promise that seven days fit the
/// card at every phone width is a test rather than a screenshot.
struct HabitBoardLayoutMetrics: Equatable {
    private static let fixedVisibleColumns = 7

    let leadingRailWidth: CGFloat
    let railTrailingPadding: CGFloat
    let iconSlotWidth: CGFloat
    let iconToTextSpacing: CGFloat
    let dayColumnWidth: CGFloat
    let cellHeight: CGFloat
    let rowHeight: CGFloat
    let headerHeight: CGFloat
    let boardPadding: CGFloat
    let cellGap: CGFloat
    let cellCornerRadius: CGFloat
    let visibleColumns: Int
    let historySpan: Int
    let showsFullWeekday: Bool
    let usesCompressedWeekday: Bool

    var pinnedRailWidth: CGFloat {
        leadingRailWidth + railTrailingPadding
    }

    var gridViewportWidth: CGFloat {
        contentWidth(dayCount: visibleColumns)
    }

    func contentWidth(dayCount: Int) -> CGFloat {
        guard dayCount > 0 else { return 0 }
        return (CGFloat(dayCount) * dayColumnWidth) + (CGFloat(max(0, dayCount - 1)) * cellGap)
    }

    /// `width` is the card's width: the scroll container less its margins,
    /// never a measurement of the card itself, which its own columns can widen.
    static func forContainerWidth(_ width: CGFloat, dynamicTypeSize: DynamicTypeSize) -> HabitBoardLayoutMetrics {
        let expandedType = dynamicTypeSize >= .accessibility1
        // Month, day number and weekday stacked, without clipping the month.
        let headerHeight: CGFloat = expandedType ? 108 : 84

        if width < 600 {
            let railTrailingPadding: CGFloat = 8
            let boardPadding: CGFloat = 8
            let minimumColumn: CGFloat = 28
            // Below 330 points (Display Zoom) the names give way, not the week.
            let railRoom = width - boardPadding * 2 - railTrailingPadding - minimumColumn * CGFloat(fixedVisibleColumns)
            let leadingRailWidth = min(110, max(64, railRoom))
            return HabitBoardLayoutMetrics(
                leadingRailWidth: leadingRailWidth,
                railTrailingPadding: railTrailingPadding,
                iconSlotWidth: 22,
                iconToTextSpacing: 6,
                dayColumnWidth: resolvedDayColumnWidth(
                    containerWidth: width,
                    leadingRailWidth: leadingRailWidth,
                    railTrailingPadding: railTrailingPadding,
                    boardPadding: boardPadding,
                    minimum: minimumColumn,
                    maximum: 52
                ),
                cellHeight: expandedType ? 60 : 56,
                rowHeight: expandedType ? 60 : 56,
                headerHeight: headerHeight,
                boardPadding: boardPadding,
                cellGap: 0,
                cellCornerRadius: 2,
                visibleColumns: fixedVisibleColumns,
                historySpan: 28,
                showsFullWeekday: false,
                usesCompressedWeekday: true
            )
        }

        let fullRegularWidth = width >= 900
        let leadingRailWidth: CGFloat = expandedType ? 152 : 148
        let railTrailingPadding: CGFloat = 12
        let boardPadding: CGFloat = 18
        return HabitBoardLayoutMetrics(
            leadingRailWidth: leadingRailWidth,
            railTrailingPadding: railTrailingPadding,
            iconSlotWidth: 22,
            iconToTextSpacing: 10,
            dayColumnWidth: resolvedDayColumnWidth(
                containerWidth: width,
                leadingRailWidth: leadingRailWidth,
                railTrailingPadding: railTrailingPadding,
                boardPadding: boardPadding,
                minimum: expandedType ? 40 : 38,
                // Seven days is the board's grammar at every width, but at
                // 900+ points the cells may grow: capped at 52, a 1366-point
                // board stopped at ~560 points and left the rest of the row
                // empty.
                maximum: fullRegularWidth ? 110 : (expandedType ? 56 : 52)
            ),
            cellHeight: expandedType ? 62 : 58,
            rowHeight: expandedType ? 62 : 58,
            headerHeight: headerHeight,
            boardPadding: boardPadding,
            cellGap: 0,
            cellCornerRadius: 2,
            visibleColumns: fixedVisibleColumns,
            historySpan: 42,
            showsFullWeekday: fullRegularWidth,
            usesCompressedWeekday: false
        )
    }

    private static func resolvedDayColumnWidth(
        containerWidth: CGFloat,
        leadingRailWidth: CGFloat,
        railTrailingPadding: CGFloat,
        boardPadding: CGFloat,
        minimum: CGFloat,
        maximum: CGFloat
    ) -> CGFloat {
        let horizontalInsets = boardPadding * 2
        let availableGridWidth = containerWidth - horizontalInsets - leadingRailWidth - railTrailingPadding
        let projectedCellWidth = floor(availableGridWidth / CGFloat(fixedVisibleColumns))
        return min(maximum, max(minimum, projectedCellWidth))
    }
}

/// "Dec 23 – 29", "Dec 29 – Jan 4". The year appears once, at the end, and
/// only when it is not this year.
enum HabitBoardRangeTitle {
    static func text(from start: Date, to end: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let showsYear = calendar.isDate(end, equalTo: now, toGranularity: .year) == false

        if calendar.isDate(start, equalTo: end, toGranularity: .month), start <= end {
            // The interval style knows where each language puts the month.
            var style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .month(.abbreviated).day()
            if showsYear { style = style.year() }
            return style.format(start..<end)
                .replacingOccurrences(of: "\u{2009}", with: " ")
                .replacingOccurrences(of: "\u{202F}", with: " ")
        }

        // Written out, because the interval style adds both years whenever a
        // week crosses into January.
        let monthDay = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .month(.abbreviated).day()
        let endStyle = showsYear ? monthDay.year() : monthDay
        return "\(start.formatted(monthDay)) – \(end.formatted(endStyle))"
    }
}
