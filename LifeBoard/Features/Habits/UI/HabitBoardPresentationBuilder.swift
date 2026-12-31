import Foundation

enum HabitBoardPresentationBuilder {
    static func cadenceLabel(
        for cadence: HabitCadenceDraft,
        calendar: Calendar = .current
    ) -> String {
        switch cadence {
        case .daily:
            return String(localized: "Every day")
        case .weekly(let daysOfWeek, _, _):
            let sortedDays = daysOfWeek.sorted()
            if sortedDays == [2, 3, 4, 5, 6] {
                return String(localized: "Weekdays")
            }
            if sortedDays == [1, 7] {
                return String(localized: "Weekends")
            }
            let formatter = calendar.shortWeekdaySymbols
            let names = sortedDays.compactMap { weekday -> String? in
                guard (1...7).contains(weekday) else { return nil }
                return formatter[weekday - 1]
            }
            return names.joined(separator: " ")
        case .interval(let days, _, _):
            return String(localized: "Every \(max(1, days)) days")
        }
    }

    /// The day a habit began: the day it was made, or an earlier one that was
    /// logged. A gap after that is a day not logged, not a day before it began.
    static func firstDay(createdAt: Date?, marks: [HabitDayMark], calendar: Calendar) -> Date? {
        guard let createdAt else { return nil }
        let firstLogged = marks.filter { $0.state != .none && $0.state != .future }.map(\.date).min()
        return calendar.startOfDay(for: min(createdAt, firstLogged ?? createdAt))
    }

    /// Days before the habit began are drawn like days still to come: it was
    /// not there to be done.
    static func buildCells(
        marks: [HabitDayMark],
        cadence: HabitCadenceDraft,
        referenceDate: Date,
        dayCount: Int,
        currentStreak: Int = 0,
        periodGoal: HabitPeriodGoal? = nil,
        scheduleAnchor: Date? = nil,
        createdAt: Date? = nil,
        calendar: Calendar = .current
    ) -> [HabitBoardCell] {
        guard dayCount > 0 else { return [] }
        let sortedMarks = marks.sorted { $0.date < $1.date }
        let marksByDay = Dictionary(uniqueKeysWithValues: sortedMarks.map {
            (calendar.startOfDay(for: $0.date), $0)
        })
        let endDay = calendar.startOfDay(for: referenceDate)
        let startDay = calendar.date(byAdding: .day, value: -(dayCount - 1), to: endDay) ?? endDay
        let firstDay = firstDay(createdAt: createdAt, marks: marks, calendar: calendar)

        var preliminary = (0..<dayCount).compactMap { offset -> HabitBoardCell? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: startDay) else { return nil }
            let dayStart = calendar.startOfDay(for: day)
            let isLogged = marksByDay[dayStart].map { $0.state != .none } ?? false
            let isBeforeHabit = firstDay.map { dayStart < $0 } ?? false
            let isWeekend = calendar.isDateInWeekend(dayStart)
            let state: HabitBoardCellState

            if dayStart > endDay || (isBeforeHabit && isLogged == false) {
                state = .future
            } else if let mark = marksByDay[dayStart] {
                state = boardState(for: mark.state, day: dayStart, cadence: cadence, scheduleAnchor: scheduleAnchor, referenceDay: endDay, calendar: calendar)
            } else if shouldOccur(on: dayStart, cadence: cadence, anchor: scheduleAnchor, calendar: calendar) {
                state = calendar.isDate(dayStart, inSameDayAs: endDay) ? .todayPending : .missed
            } else {
                state = .bridge(kind: .single, source: .notScheduled)
            }

            return HabitBoardCell(
                date: dayStart,
                state: state,
                isToday: calendar.isDate(dayStart, inSameDayAs: endDay),
                isWeekend: isWeekend
            )
        }

        if periodGoal != nil {
            // "3 times a week" leaves four quiet days a week, not four misses.
            for index in preliminary.indices where preliminary[index].state == .missed {
                preliminary[index] = HabitBoardCell(
                    date: preliminary[index].date,
                    state: .bridge(kind: .single, source: .notScheduled),
                    isToday: preliminary[index].isToday,
                    isWeekend: preliminary[index].isWeekend
                )
            }
        }
        bridgeCoveredDays(in: &preliminary, currentStreak: currentStreak)

        var streakDepth = 0
        for index in preliminary.indices {
            switch preliminary[index].state {
            case .done:
                streakDepth += 1
                preliminary[index] = HabitBoardCell(
                    date: preliminary[index].date,
                    state: .done(depth: min(streakDepth, 8)),
                    isToday: preliminary[index].isToday,
                    isWeekend: preliminary[index].isWeekend
                )
            case .bridge, .todayPending:
                continue
            case .missed:
                streakDepth = 0
            case .future:
                continue
            }
        }

        return classifyBridgeKinds(in: preliminary)
    }

    /// The streaks are the habit's stored ones. Counting them from `cells`
    /// capped a 120-day run at the 28 days this screen happens to load.
    static func metrics(
        for cells: [HabitBoardCell],
        currentStreak: Int,
        bestStreak: Int
    ) -> HabitBoardRowMetrics {
        let totalCount = cells.filter(\.isSuccess).count
        let weekCount = Array(cells.suffix(7)).filter(\.isSuccess).count
        let monthCount = Array(cells.suffix(30)).filter(\.isSuccess).count
        let yearCount = Array(cells.suffix(365)).filter(\.isSuccess).count

        return HabitBoardRowMetrics(
            currentStreak: currentStreak,
            bestStreak: bestStreak,
            totalCount: totalCount,
            weekCount: weekCount,
            monthCount: monthCount,
            yearCount: yearCount
        )
    }

    static func remapVisibleDisplayDepths(
        in cells: [HabitBoardCell]
    ) -> [HabitBoardCell] {
        var resolved = cells
        var visibleRunDepth = 0

        for index in resolved.indices {
            switch resolved[index].state {
            case .done:
                visibleRunDepth += 1
                resolved[index] = HabitBoardCell(
                    date: resolved[index].date,
                    state: .done(depth: min(visibleRunDepth, 8)),
                    isToday: resolved[index].isToday,
                    isWeekend: resolved[index].isWeekend
                )
            case .bridge, .todayPending:
                continue
            case .missed, .future:
                visibleRunDepth = 0
            }
        }

        return resolved
    }

    static func aggregateDays(
        from rows: [HabitBoardRowPresentation],
        dayCount: Int
    ) -> [HabitBoardAggregateDay] {
        guard let firstRow = rows.first else { return [] }
        let visibleRows = rows.filter { $0.cells.count >= dayCount }
        guard visibleRows.isEmpty == false else { return [] }

        let startIndex = max(0, firstRow.cells.count - dayCount)
        return (startIndex..<firstRow.cells.count).map { index in
            let cells = visibleRows.map { $0.cells[index] }
            return HabitBoardAggregateDay(
                date: firstRow.cells[index].date,
                completedCount: cells.filter(\.isSuccess).count,
                habitCount: cells.filter { $0.state != .future }.count,
                isToday: firstRow.cells[index].isToday
            )
        }
    }

    static func splitHomeRows(
        _ rows: [HomeHabitRow]
    ) -> (primary: [HomeHabitRow], recovery: [HomeHabitRow], quiet: [HomeHabitRow]) {
        var primary: [HomeHabitRow] = []
        var recovery: [HomeHabitRow] = []
        var quiet: [HomeHabitRow] = []

        for row in rows {
            if row.trackingMode == .lapseOnly, row.state == .tracking, row.riskState == .stable {
                quiet.append(row)
                continue
            }

            if row.state == .overdue
                || row.state == .lapsedToday
                || row.riskState != .stable {
                recovery.append(row)
            } else {
                primary.append(row)
            }
        }

        return (
            primary,
            recovery,
            quiet
        )
    }

    private static func boardState(
        for markState: HabitDayState,
        day: Date,
        cadence: HabitCadenceDraft,
        scheduleAnchor: Date?,
        referenceDay: Date,
        calendar: Calendar
    ) -> HabitBoardCellState {
        switch markState {
        case .success:
            return .done(depth: 1)
        case .failure:
            return .missed
        case .skipped:
            return .bridge(kind: .single, source: .skipped)
        case .future:
            return .future
        case .none:
            if day > referenceDay {
                return .future
            }
            if shouldOccur(on: day, cadence: cadence, anchor: scheduleAnchor, calendar: calendar) {
                return calendar.isDate(day, inSameDayAs: referenceDay) ? .todayPending : .missed
            }
            return .bridge(kind: .single, source: .notScheduled)
        }
    }

    /// `anchor` is the day the scheduler counts an interval from. Without it
    /// an "every 3 days" habit is placed on days it was never due.
    static func shouldOccur(
        on date: Date,
        cadence: HabitCadenceDraft,
        anchor: Date? = nil,
        calendar: Calendar
    ) -> Bool {
        switch cadence {
        case .daily:
            return true
        case .weekly(let daysOfWeek, _, _):
            let weekday = calendar.component(.weekday, from: date)
            return daysOfWeek.contains(weekday)
        case .interval(let days, _, _):
            let firstDay = calendar.startOfDay(for: anchor ?? Date(timeIntervalSinceReferenceDate: 0))
            let offset = calendar.dateComponents([.day], from: firstDay, to: calendar.startOfDay(for: date)).day ?? 0
            return offset.isMultiple(of: max(1, days))
        }
    }

    /// A day not done inside the current run is one a cover day absorbed. The
    /// run's length says how far back it reaches, so no second rule is needed.
    private static func bridgeCoveredDays(in cells: inout [HabitBoardCell], currentStreak: Int) {
        var remaining = currentStreak
        for index in cells.indices.reversed() where remaining > 0 {
            switch cells[index].state {
            case .done:
                remaining -= 1
            case .missed:
                cells[index] = HabitBoardCell(
                    date: cells[index].date,
                    state: .bridge(kind: .single, source: .covered),
                    isToday: cells[index].isToday,
                    isWeekend: cells[index].isWeekend
                )
            case .bridge, .todayPending, .future:
                continue
            }
        }
    }

    private static func classifyBridgeKinds(in cells: [HabitBoardCell]) -> [HabitBoardCell] {
        var resolved = cells
        var index = 0

        while index < resolved.count {
            guard case let .bridge(_, source) = resolved[index].state else {
                index += 1
                continue
            }

            let start = index
            var end = index
            while end + 1 < resolved.count {
                guard case .bridge = resolved[end + 1].state else { break }
                end += 1
            }

            let previousDone = nearestDoneState(in: resolved, before: start)
            let nextDone = nearestDoneState(in: resolved, after: end)
            let count = (start...end).count

            for current in start...end {
                let kind: HabitBridgeKind
                if count == 1 {
                    if previousDone && nextDone {
                        kind = .single
                    } else if previousDone {
                        kind = .start
                    } else if nextDone {
                        kind = .end
                    } else {
                        kind = .middle
                    }
                } else if current == start {
                    kind = previousDone ? .start : .middle
                } else if current == end {
                    kind = nextDone ? .end : .middle
                } else {
                    kind = .middle
                }

                resolved[current] = HabitBoardCell(
                    date: resolved[current].date,
                    state: .bridge(kind: kind, source: source),
                    isToday: resolved[current].isToday,
                    isWeekend: resolved[current].isWeekend
                )
            }

            index = end + 1
        }

        return resolved
    }

    private static func nearestDoneState(in cells: [HabitBoardCell], before index: Int) -> Bool {
        guard index > 0 else { return false }
        for cursor in stride(from: index - 1, through: 0, by: -1) {
            switch cells[cursor].state {
            case .done:
                return true
            case .bridge, .todayPending:
                continue
            case .missed, .future:
                return false
            }
        }
        return false
    }

    private static func nearestDoneState(in cells: [HabitBoardCell], after index: Int) -> Bool {
        guard index < cells.count - 1 else { return false }
        for cursor in (index + 1)..<cells.count {
            switch cells[cursor].state {
            case .done:
                return true
            case .bridge, .todayPending:
                continue
            case .missed, .future:
                return false
            }
        }
        return false
    }
}

private extension HabitBoardCell {
    var isSuccess: Bool {
        if case .done = state {
            return true
        }
        return false
    }
}
