import Foundation

extension HabitDetailViewModel {
    /// What today's ring means for this habit.
    var todayKind: HomeHabitKind {
        HomeHabitKind.resolve(kind: row.kind, trackingMode: row.trackingMode, hasAmountTarget: todayTarget != nil)
    }

    var todaySmallAmount: Double? {
        guard let goal = todayTarget.flatMap(HabitAmountRule.target(for:)),
              let small = HabitAmountRule.countingAmount(for: row.targetConfig), small < goal else { return nil }
        return small
    }

    var isSmallAmountToday: Bool {
        guard let small = todaySmallAmount, let goal = todayTarget.flatMap(HabitAmountRule.target(for:)) else { return false }
        return todayAmount >= small && todayAmount < goal
    }

    public var detailCalendarWeeks: [HabitDetailCalendarWeek] {
        calendarViewState.weeks.map { week in
            HabitDetailCalendarWeek(
                startDate: week.startDate,
                monthLabel: week.monthLabel,
                cells: week.cells.map(\.cell)
            )
        }
    }

    /// What tapping a day offers.
    func dayOptions(for cell: HabitDetailDayCell) -> [HabitDayOption] {
        HabitDayOption.options(for: row, isToday: cell.isToday, logsAmounts: todayTarget != nil)
    }

    /// "2 of 3 this week" for a weekly or monthly goal.
    var periodProgress: HomeHabitCopy.PeriodProgress? {
        guard let goal = HabitPeriodGoal(row.targetConfig) else { return nil }
        let calendar = Calendar.habitWeek(weekStartsOn: WorkspacePreferencesStore.shared.load().weekStartsOn)
        let done = goal.daysDone(in: historyMarks, on: Date(), calendar: calendar)
        return .init(text: goal.progressText(done: done), isMet: done >= goal.count)
    }

    public var availableIconOptions: [HabitIconOption] {
        let cacheKey = IconSearchCacheKey(
            query: draft.iconSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            kind: draft.kind,
            lifeAreaID: draft.lifeAreaID
        )
        if let iconOptionsCache, iconOptionsCache.key == cacheKey {
            return iconOptionsCache.options
        }

        let preferredLifeAreaName = lifeAreas.first(where: { $0.id == draft.lifeAreaID })?.name
        let options = iconCatalog.search(
            query: draft.iconSearchQuery,
            habitKind: draft.kind,
            preferredLifeAreaName: preferredLifeAreaName
        )
        iconOptionsCache = (cacheKey, options)
        return options
    }

    public var selectedIconOption: HabitIconOption? {
        guard let selectedIconSymbolName = draft.selectedIconSymbolName else { return nil }
        return iconCatalog.all.first(where: { $0.symbolName == selectedIconSymbolName })
    }

    public var canSave: Bool {
        draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            && draft.lifeAreaID != nil
            && editorReminderWindowValidationError == nil
            && isSaving == false
    }
}
