import SwiftUI

/// The board's column arithmetic. Pure, so the promise that seven days fit the
/// card at every phone width is a test rather than a screenshot.
struct HabitBoardLayoutMetrics: Equatable {
    private static let fixedVisibleColumns = 7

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
        let large = dynamicTypeSize.isAccessibilitySize
        let padding: CGFloat = width >= 600 ? 16 : 8
        // Names run above the seven days. Every row shares its header's
        // exact grid, including in split view and with Display Zoom.
        let dayWidth = max(1, floor((width - 2 * padding) / CGFloat(fixedVisibleColumns)))
        return HabitBoardLayoutMetrics(
            dayColumnWidth: dayWidth,
            cellHeight: large ? 48 : 40,
            rowHeight: large ? 52 : 44,
            headerHeight: large ? 84 : 72,
            boardPadding: padding,
            cellGap: 0,
            cellCornerRadius: Radius.field,
            visibleColumns: fixedVisibleColumns,
            historySpan: width >= 600 ? 42 : 28,
            showsFullWeekday: dayWidth >= 76,
            usesCompressedWeekday: large || dayWidth < 56
        )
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
