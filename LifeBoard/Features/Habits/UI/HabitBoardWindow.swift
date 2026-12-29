import Foundation

/// The days a board shows, which may end before today.
///
/// History is always read and drawn through today, then cut to the window. A
/// streak runs up to today, so drawing a past window as if it ended today
/// coloured old days with a streak they were never part of.
struct HabitBoardWindow: Equatable, Sendable {
    let today: Date
    /// Days between the window's last day and today.
    let daysBack: Int

    init(endingOn: Date, now: Date, calendar: Calendar) {
        today = calendar.startOfDay(for: now)
        daysBack = max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: endingOn), to: today).day ?? 0)
    }

    /// Days to read so a window of `dayCount` days is covered through today.
    func span(_ dayCount: Int) -> Int { dayCount + daysBack }

    /// Where paging lands. Nothing past today has happened yet, so the last
    /// window ends today.
    static func end(moving endingOn: Date, byDays offset: Int, now: Date, calendar: Calendar) -> Date {
        let moved = calendar.date(byAdding: .day, value: offset, to: endingOn) ?? endingOn
        return calendar.startOfDay(for: moved) >= calendar.startOfDay(for: now) ? now : moved
    }
}

extension HabitBoardPresentationBuilder {
    /// One habit's row for `window`. `visibleCount` keeps only the last days of
    /// the window and restarts the shading there.
    static func row(
        for habit: HabitLibraryRow,
        marks: [HabitDayMark],
        window: HabitBoardWindow,
        dayCount: Int,
        visibleCount: Int? = nil,
        calendar: Calendar
    ) -> HabitBoardRowPresentation {
        let throughToday = buildCells(
            marks: marks,
            cadence: habit.cadence,
            referenceDate: window.today,
            dayCount: window.span(dayCount),
            currentStreak: habit.currentStreak,
            periodGoal: HabitPeriodGoal(habit.targetConfig),
            scheduleAnchor: habit.scheduleAnchor,
            createdAt: habit.createdAt,
            calendar: calendar
        )
        let cells = Array(throughToday.dropLast(window.daysBack))
        let metrics = metrics(for: cells, currentStreak: habit.currentStreak, bestStreak: habit.bestStreak)
        return HabitBoardRowPresentation(
            habitID: habit.habitID,
            title: habit.title,
            iconSymbolName: habit.icon?.symbolName ?? "circle.dashed",
            accentHex: habit.colorHex,
            colorFamily: HabitColorFamily.family(for: habit.colorHex, fallback: habit.kind == .positive ? .green : .coral),
            currentStreak: metrics.currentStreak,
            bestStreak: metrics.bestStreak,
            cells: visibleCount.map { remapVisibleDisplayDepths(in: Array(cells.suffix($0))) } ?? cells,
            metrics: metrics
        )
    }

    /// Longest streak first, then by name.
    static func boardOrder(_ lhs: HabitBoardRowPresentation, _ rhs: HabitBoardRowPresentation) -> Bool {
        if lhs.currentStreak != rhs.currentStreak { return lhs.currentStreak > rhs.currentStreak }
        return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
    }
}
